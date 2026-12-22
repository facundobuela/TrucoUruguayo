import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:truco_core/truco_core.dart';

import 'config.dart';
import 'game_table.dart';
import 'session.dart';
import 'store.dart';

/// Conexiones, cuentas, búsqueda de rival y salas con código.
///
/// Funciona como un único proceso: las mesas y la cola viven en memoria.
class GameServer {
  GameServer({
    required this.config,
    required this.store,
    void Function(String message)? log,
    TrucoMatch Function()? matchFactory,
  })  : log = log ?? ((m) => stderr.writeln(m)),
        _matchFactory = matchFactory;

  final ServerConfig config;
  final Store store;
  final void Function(String message) log;
  final TrucoMatch Function()? _matchFactory;

  HttpServer? _http;
  final Set<WebSocket> _sockets = {};
  final Map<String, Session> _sessions = {};
  final Set<GameTable> _tables = {};

  /// Quienes buscan rival, en orden de llegada, y cuándo se les pone un bot.
  final Map<Session, Timer> _queue = {};

  final Map<String, Session> _rooms = {};

  /// Las búsquedas consultan la base: se procesan de a una para que nadie
  /// quede emparejado dos veces.
  Future<void> _matchmaking = Future.value();

  final Map<String, List<DateTime>> _newAccounts = {};

  static const _maxMessageLength = 2048;
  static const _helloTimeout = Duration(seconds: 10);
  static const _pingInterval = Duration(seconds: 5);

  int get port => _http!.port;

  Future<void> start() async {
    final cancelled = await store.cancelOpenMatches();
    if (cancelled > 0) log('Partidas interrumpidas anuladas: $cancelled');
    final http =
        _http = await HttpServer.bind(InternetAddress.anyIPv4, config.port);
    http.listen(_onRequest, onError: (Object e) => log('HTTP: $e'));
  }

  Future<void> stop() async {
    await _http?.close();
    _queue.keys.toList().forEach(_stopWaiting);
    await Future.wait([for (final t in _tables.toList()) t.cancel()]);
    await Future.wait([
      for (final s in _sockets.toList())
        s.close(WebSocketStatus.goingAway).timeout(
              const Duration(seconds: 2),
              onTimeout: () {},
            ),
    ]);
    await _http?.close(force: true);
  }

  Future<void> _onRequest(HttpRequest request) async {
    try {
      if (request.uri.path == '/health') {
        request.response.write('ok');
        await request.response.close();
      } else if (request.uri.path == '/ws' &&
          WebSocketTransformer.isUpgradeRequest(request)) {
        final header = config.clientIpHeader;
        final ip = (header == null ? null : request.headers.value(header)) ??
            request.connectionInfo?.remoteAddress.address ??
            '';
        _onSocket(await WebSocketTransformer.upgrade(request), ip);
      } else {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    } catch (e) {
      log('Pedido fallido: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Conexiones
  // ---------------------------------------------------------------------------

  void _onSocket(WebSocket socket, String ip) {
    socket.pingInterval = _pingInterval; // detecta conexiones muertas
    _sockets.add(socket);

    Session? session;
    var windowStart = DateTime.now();
    var messagesInWindow = 0;
    final helloTimer = Timer(_helloTimeout, () {
      if (session == null) unawaited(socket.close());
    });

    Future<void> handle(Object? data) async {
      if (socket.closeCode != null) return;
      final current = session;
      // Otra conexión de la misma cuenta tomó su lugar.
      if (current != null && !identical(current.socket, socket)) return;
      try {
        final message = _parse(data);
        if (current != null) {
          await _onMessage(current, message);
        } else if (message['type'] == Protocol.hello) {
          session = await _hello(socket, message, ip);
        } else {
          throw const FormatException('Falta HELLO');
        }
      } on FormatException catch (e) {
        _sendError(socket, Protocol.badRequest, e.message);
      } catch (e, st) {
        log('Error al procesar un mensaje: $e\n$st');
        _sendError(socket, Protocol.serverError,
            'Hubo un problema en el servidor. Probá de nuevo.');
      }
    }

    // Los mensajes de una conexión se procesan en orden.
    var pending = Future<void>.value();
    socket.listen(
      (data) {
        final now = DateTime.now();
        if (now.difference(windowStart) > const Duration(seconds: 1)) {
          windowStart = now;
          messagesInWindow = 0;
        }
        if (++messagesInWindow > config.maxMessagesPerSecond) {
          unawaited(socket.close(WebSocketStatus.policyViolation));
          return;
        }
        pending = pending.then((_) => handle(data));
      },
      onError: (Object _) {},
      onDone: () {
        helloTimer.cancel();
        _sockets.remove(socket);
        pending.whenComplete(() {
          final s = session;
          if (s != null && identical(s.socket, socket)) _onDisconnected(s);
        });
      },
    );
  }

  static Map<String, dynamic> _parse(Object? data) {
    if (data is! String || data.length > _maxMessageLength) {
      throw const FormatException('Mensaje inválido');
    }
    final json = jsonDecode(data);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Mensaje inválido');
    }
    return json;
  }

  static void _sendError(WebSocket socket, String code, String message) =>
      Session.sendTo(socket, Protocol.errorMessage(code, message));

  /// Identifica al jugador, o le crea una cuenta. Devuelve `null` si no pudo.
  Future<Session?> _hello(
      WebSocket socket, Map<String, dynamic> message, String ip) async {
    final token = message['token'];
    final name = _cleanName(message['name']);
    Account? account;
    String? newToken;
    if (token is String) {
      account = await store.findByToken(token);
      if (account == null) {
        _sendError(socket, Protocol.invalidToken, 'La cuenta no existe.');
        return null;
      }
      if (name != null && name != account.name) {
        await store.rename(account.id, name);
        account = Account(id: account.id, name: name, coins: account.coins);
      }
    } else {
      if (!_allowNewAccount(ip)) {
        _sendError(socket, Protocol.tooManyRequests,
            'Se crearon muchas cuentas desde esta red. Probá más tarde.');
        return null;
      }
      final created = await store.createGuest(
        name ?? 'Invitado ${1000 + Random.secure().nextInt(9000)}',
      );
      account = created.account;
      newToken = created.token;
    }

    final session = _sessions.putIfAbsent(
        account.id, () => Session(account!.id, account.name));
    final previous = session.socket;
    if (previous != null) {
      _sendError(previous, Protocol.replaced,
          'Tu cuenta se conectó desde otro dispositivo.');
      unawaited(previous.close());
      _stopWaiting(session);
    }
    session
      ..socket = socket
      ..name = account.name;
    final table = session.table;
    session.send({
      'type': Protocol.welcome,
      'playerId': session.id,
      'name': session.name,
      'coins': account.coins,
      if (newToken != null) 'token': newToken,
      'inMatch': table != null,
      'rewards': {'human': config.humanReward, 'bot': config.botReward},
    });
    table?.reconnected(table.seatOf(session));
    return session;
  }

  bool _allowNewAccount(String ip) {
    final since = DateTime.now().subtract(const Duration(hours: 1));
    _newAccounts.removeWhere((_, times) => times.last.isBefore(since));
    final times = _newAccounts[ip] ?? [];
    times.removeWhere((t) => t.isBefore(since));
    if (times.length >= config.maxNewAccountsPerHour) return false;
    _newAccounts[ip] = times..add(DateTime.now());
    return true;
  }

  /// Nombre visible para el rival: hasta 16 letras, números, espacios, `_` y `-`.
  static String? _cleanName(Object? raw) {
    if (raw is! String) return null;
    final name = raw
        .replaceAll(RegExp(r'[^\p{L}\p{N} _-]', unicode: true), '')
        .replaceAll(RegExp(' +'), ' ')
        .trim();
    if (name.isEmpty) return null;
    final runes = name.runes;
    return runes.length <= 16
        ? name
        : String.fromCharCodes(runes.take(16)).trim();
  }

  void _onDisconnected(Session s) {
    s.socket = null;
    _stopWaiting(s);
    final table = s.table;
    if (table != null) {
      table.disconnected(table.seatOf(s));
    } else {
      _forgetIfIdle(s);
    }
  }

  void _forgetIfIdle(Session s) {
    if (!s.isConnected && s.table == null) _sessions.remove(s.id);
  }

  // ---------------------------------------------------------------------------
  // Mensajes
  // ---------------------------------------------------------------------------

  Future<void> _onMessage(Session s, Map<String, dynamic> message) async {
    final table = s.table;
    switch (message['type']) {
      case Protocol.heartbeat:
        s.send({'type': Protocol.heartbeat});
      case Protocol.quickMatch:
        return _quickMatch(s);
      case Protocol.createRoom:
        return _createRoom(s);
      case Protocol.joinRoom:
        return _joinRoom(s, message['code']);
      case Protocol.cancelQueue:
        _stopWaiting(s);
        s.send({'type': Protocol.queueCancelled});
      case Protocol.nextHand:
        table?.readyForNextHand(table.seatOf(s));
      case Protocol.leaveMatch:
        table?.leave(table.seatOf(s));
      default:
        final action = Protocol.parseAction(message);
        if (action == null) throw const FormatException('Mensaje desconocido');
        table?.act(table.seatOf(s), action);
    }
  }

  void _stopWaiting(Session s) {
    _queue.remove(s)?.cancel();
    _rooms.removeWhere((_, owner) => owner == s);
  }

  bool _isBusy(Session s) {
    if (s.table == null) return false;
    s.sendError(Protocol.busy, 'Ya estás jugando una partida.');
    return true;
  }

  Future<void> _quickMatch(Session s) async {
    if (_isBusy(s)) return;
    _stopWaiting(s);
    _queue[s] = Timer(config.botFallbackDelay, () {
      _exclusive(() => _pairWithBot(s)).catchError((Object e) {
        log('No se pudo armar la partida con el bot: $e');
        _stopWaiting(s);
        s.sendError(Protocol.serverError,
            'No pudimos armar la partida. Probá de nuevo.');
      });
    });
    s.send({'type': Protocol.queueWaiting});
    await _exclusive(() => _pairUp(s));
  }

  Future<void> _exclusive(Future<void> Function() fn) {
    final result = _matchmaking.then((_) => fn());
    _matchmaking = result.catchError((Object _) {});
    return result;
  }

  DateTime get _yesterday => DateTime.now().subtract(const Duration(hours: 24));

  /// Busca una persona para [s], que está en la cola.
  Future<void> _pairUp(Session s) async {
    for (final rival in _queue.keys.toList()) {
      if (rival == s) continue;
      final played =
          await store.matchesBetween(s.id, rival.id, since: _yesterday);
      if (!_queue.containsKey(s)) return; // canceló o se desconectó
      if (played >= config.maxMatchesPerPair || !_queue.containsKey(rival)) {
        continue;
      }
      await _openTable(rival, s, reward: config.humanReward);
      return;
    }
  }

  Future<void> _pairWithBot(Session s) async {
    if (!_queue.containsKey(s)) return;
    final rewarded = await store.botRewardsOf(s.id, since: _yesterday);
    if (!_queue.containsKey(s)) return;
    await _openTable(s, null,
        reward: rewarded < config.maxBotRewardsPerDay ? config.botReward : 0);
  }

  void _createRoom(Session s) {
    if (_isBusy(s)) return;
    _stopWaiting(s);
    String code;
    do {
      code = _randomCode();
    } while (_rooms.containsKey(code));
    _rooms[code] = s;
    s.send({'type': Protocol.roomCreated, 'code': code});
  }

  /// Código corto, sin letras ni números que se confundan al dictarlo.
  static String _randomCode() {
    const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    return [
      for (var i = 0; i < 5; i++) alphabet[random.nextInt(alphabet.length)]
    ].join();
  }

  Future<void> _joinRoom(Session s, Object? code) async {
    if (code is! String) throw const FormatException('Falta el código');
    if (_isBusy(s)) return;
    await _exclusive(() async {
      final owner = _rooms[code.trim().toUpperCase()];
      if (owner == null || owner == s) {
        s.sendError(
            Protocol.roomNotFound, 'No hay ninguna sala con ese código.');
        return;
      }
      await _openTable(owner, s, reward: 0, quick: false);
    });
  }

  /// Sienta a [a] con [b], o con el bot si [b] es `null`.
  Future<void> _openTable(Session a, Session? b,
      {required int reward, bool quick = true}) async {
    if (a.table != null || b?.table != null) return;
    final matchId = await store.openMatch(
        playerA: a.id, playerB: b?.id, reward: reward, quick: quick);
    _stopWaiting(a);
    if (b != null) _stopWaiting(b);
    // Si alguno se fue mientras se abría la partida, la mesa lo espera como en
    // cualquier otro corte (su sesión tiene que seguir registrada); y si ya
    // volvió, se sienta con su sesión nueva.
    final playerA = _sessions.putIfAbsent(a.id, () => a);
    final playerB = b == null ? null : _sessions.putIfAbsent(b.id, () => b);
    final table = GameTable(
      config: config,
      store: store,
      matchId: matchId,
      reward: reward,
      playerA: playerA,
      playerB: playerB,
      match: _matchFactory?.call(),
      log: log,
      onClosed: (t) {
        _tables.remove(t);
        _forgetIfIdle(playerA);
        if (playerB != null) _forgetIfIdle(playerB);
      },
    );
    _tables.add(table);
    table.start();
  }
}
