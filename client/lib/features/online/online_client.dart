import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:truco_core/truco_core.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../game/audio/game_audio.dart';
import 'online_account_store.dart';
import 'online_game_controller.dart';

enum OnlineStatus {
  connecting,
  ready,

  /// Se cortó o no se pudo conectar: se reintenta solo.
  disconnected,

  /// La cuenta se abrió en otro dispositivo: no se reintenta.
  replaced,
}

/// Qué está esperando el jugador en la sala.
enum OnlineWait { none, opponent, friend }

typedef ChannelFactory = WebSocketChannel Function(Uri server);

/// Conexión con el servidor de partidas: cuenta, búsqueda de rival y mesa.
///
/// Mientras exista se reconecta sola. Al volver a una partida en curso, la
/// misma [game] sigue donde estaba.
class OnlineClient extends ChangeNotifier {
  OnlineClient({
    required this.server,
    required this.accounts,
    this.audio,
    ChannelFactory? connect,
    this.retryDelay = const Duration(seconds: 1),
  }) : _connect = connect ?? WebSocketChannel.connect;

  final Uri server;
  final OnlineAccountStore accounts;
  final GameAudio? audio;

  /// Espera antes del primer reintento; se duplica en cada uno (hasta 8 veces).
  final Duration retryDelay;
  final ChannelFactory _connect;

  OnlineStatus status = OnlineStatus.connecting;
  OnlineWait waiting = OnlineWait.none;
  String name = '';
  int coins = 0;

  /// Monedas por ganarle a una persona y al bot.
  int humanReward = 0;
  int botReward = 0;

  /// Código de la sala creada, para pasarle a un amigo.
  String? roomCode;

  /// Partida abierta, o `null`.
  OnlineGameController? game;

  /// Último error para mostrar una sola vez (ver [takeError]).
  String? _error;

  WebSocketChannel? _channel;
  StreamSubscription<Object?>? _subscription;
  Timer? _retryTimer;
  int _retries = 0;
  Timer? _heartbeat;
  DateTime _lastData = DateTime.now();
  bool _disposed = false;

  /// Interpreta la dirección del servidor; `null` si falta o no sirve. Una
  /// versión publicada sólo acepta conexiones cifradas.
  static Uri? parseServer(String raw, {required bool requireTls}) {
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.host.isEmpty) return null;
    if (uri.scheme != 'wss' && (requireTls || uri.scheme != 'ws')) return null;
    return uri.path.isEmpty || uri.path == '/' ? uri.replace(path: '/ws') : uri;
  }

  // ---------------------------------------------------------------------------
  // Conexión
  // ---------------------------------------------------------------------------

  Future<void> connect() async {
    _dropChannel();
    status = OnlineStatus.connecting;
    waiting = OnlineWait.none;
    roomCode = null;
    _notify();
    try {
      final account = await accounts.load();
      if (_disposed) return;
      name = account.name ?? name;
      final channel = _channel = _connect(server);
      await channel.ready.timeout(const Duration(seconds: 10));
      if (_disposed || channel != _channel) {
        unawaited(channel.sink.close());
        return;
      }
      _subscription = channel.stream.listen(
        _onData,
        onError: (Object _) {},
        onDone: _onClosed,
      );
      _hello(token: account.token, name: account.name);
      _startHeartbeat();
    } catch (e) {
      if (!_disposed) _onClosed();
    }
  }

  void _hello({String? token, String? name}) =>
      _send({'type': Protocol.hello, 'token': ?token, 'name': ?name});

  /// Al cambiar de Wi-Fi a datos la conexión puede morir sin avisar: si el
  /// servidor deja de contestar se da por cortada.
  void _startHeartbeat() {
    _lastData = DateTime.now();
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      if (DateTime.now().difference(_lastData) > const Duration(seconds: 12)) {
        _onClosed();
      } else {
        _send({'type': Protocol.heartbeat});
      }
    });
  }

  void _send(Map<String, dynamic> message) =>
      _channel?.sink.add(jsonEncode(message));

  void _dropChannel() {
    _retryTimer?.cancel();
    _heartbeat?.cancel();
    _subscription?.cancel();
    _subscription = null;
    _channel?.sink.close().ignore();
    _channel = null;
  }

  void _onClosed() {
    if (_disposed || status == OnlineStatus.replaced) return;
    _dropChannel();
    status = OnlineStatus.disconnected;
    waiting = OnlineWait.none;
    roomCode = null;
    game?.connectionLost();
    _retryTimer = Timer(retryDelay * (1 << _retries.clamp(0, 3)), connect);
    _retries++;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _dropChannel();
    game?.dispose();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Pedidos del jugador
  // ---------------------------------------------------------------------------

  void quickMatch() => _send({'type': Protocol.quickMatch});
  void createRoom() => _send({'type': Protocol.createRoom});
  void joinRoom(String code) =>
      _send({'type': Protocol.joinRoom, 'code': code});
  void cancelWait() => _send({'type': Protocol.cancelQueue});

  /// Cambia el nombre visible (se informa al volver a identificarse).
  Future<void> rename(String name) async {
    await accounts.saveName(name);
    if (!_disposed) await connect();
  }

  /// El jugador salió de la mesa.
  void closeGame() {
    game?.dispose();
    game = null;
  }

  /// Devuelve el último error y lo descarta.
  String? takeError() {
    final e = _error;
    _error = null;
    return e;
  }

  // ---------------------------------------------------------------------------
  // Mensajes del servidor
  // ---------------------------------------------------------------------------

  void _onData(Object? data) {
    if (_disposed) return;
    _lastData = DateTime.now();
    try {
      _onMessage(jsonDecode(data as String) as Map<String, dynamic>);
    } catch (e, st) {
      // Un mensaje que esta versión no entiende: se vuelve a pedir el estado.
      debugPrint('Mensaje del servidor no válido: $e\n$st');
      _onClosed();
    }
  }

  void _onMessage(Map<String, dynamic> m) {
    switch (m['type']) {
      case Protocol.welcome:
        _onWelcome(m);
      case Protocol.queueWaiting:
        waiting = OnlineWait.opponent;
        roomCode = null;
      case Protocol.roomCreated:
        waiting = OnlineWait.friend;
        roomCode = m['code'] as String;
      case Protocol.queueCancelled:
        waiting = OnlineWait.none;
        roomCode = null;
      case Protocol.matchStarted:
        _onMatchStarted(m);
      case Protocol.events || Protocol.reconnectSnapshot:
        game?.receive(
          OnlineTableState.fromJson(m),
          snapshot: m['type'] == Protocol.reconnectSnapshot,
        );
      case Protocol.opponentDisconnected:
        game?.opponentConnection(
          waitFor: Duration(milliseconds: m['msLeft'] as int),
        );
      case Protocol.opponentReconnected:
        game?.opponentConnection(waitFor: null);
      case Protocol.matchEnded:
        coins = m['coins'] as int? ?? coins;
        game?.ended(OnlineMatchResult.fromJson(m));
      case Protocol.error:
        _onError(m['code'] as String, m['message'] as String);
    }
    _notify();
  }

  void _onWelcome(Map<String, dynamic> m) {
    status = OnlineStatus.ready;
    _retries = 0;
    name = m['name'] as String;
    coins = m['coins'] as int;
    final rewards = m['rewards'] as Map<String, dynamic>;
    humanReward = rewards['human'] as int;
    botReward = rewards['bot'] as int;
    final token = m['token'] as String?;
    if (token != null) {
      unawaited(accounts.saveToken(token));
      unawaited(accounts.saveName(name));
    }
    if (m['inMatch'] != true) game?.endedWhileAway();
  }

  void _onMatchStarted(Map<String, dynamic> m) {
    waiting = OnlineWait.none;
    roomCode = null;
    final current = game;
    if (current != null && !current.isMatchOver) return; // es la misma
    current?.dispose();
    game = OnlineGameController(
      send: _send,
      opponentName: m['opponentName'] as String,
      opponentIsBot: m['opponentIsBot'] as bool,
      reward: m['reward'] as int,
      audio: audio,
    );
  }

  void _onError(String code, String message) {
    switch (code) {
      case Protocol.invalidToken:
        // La cuenta ya no existe en el servidor: se empieza una nueva.
        unawaited(accounts.saveToken(null));
        _hello(name: name.isEmpty ? null : name);
      case Protocol.replaced:
        status = OnlineStatus.replaced;
        waiting = OnlineWait.none;
        game?.connectionReplaced();
      case Protocol.illegalAction when game != null:
        game!.rejected(message);
      default:
        _error = message;
        waiting = OnlineWait.none;
        roomCode = null;
    }
  }
}
