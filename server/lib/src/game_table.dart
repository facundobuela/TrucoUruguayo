import 'dart:async';
import 'dart:math';

import 'package:truco_core/truco_core.dart';

import 'config.dart';
import 'session.dart';
import 'store.dart';

/// Una partida entre dos personas, o entre una persona y el bot. Es la única que
/// conoce todas las cartas: cada jugador, también el bot, recibe su [HandView].
class GameTable {
  GameTable({
    required this.config,
    required this.store,
    required this.matchId,
    required this.reward,
    required Session playerA,
    required Session? playerB,
    required this.onClosed,
    required this.log,
    TrucoMatch? match,
  })  : _players = {Seat.a: playerA, if (playerB != null) Seat.b: playerB},
        _match = match ??
            TrucoMatch(
                firstMano: Random.secure().nextBool() ? Seat.a : Seat.b) {
    for (final p in _players.values) {
      p.table = this;
    }
  }

  final ServerConfig config;
  final Store store;
  final String matchId;

  /// Monedas que se lleva quien gane.
  final int reward;

  /// Se invoca cuando la mesa terminó y los jugadores ya quedaron libres.
  final void Function(GameTable table) onClosed;
  final void Function(String message) log;

  final Map<Seat, Session> _players;
  final TrucoMatch _match;

  /// Ocupa el asiento que no tiene jugador.
  final HeuristicBot _bot = HeuristicBot();
  final Random _random = Random();
  Timer? _botTimer;

  Timer? _turnTimer;
  DateTime? _turnDeadline;

  /// Tiempo que le quedaba al turno cuando se congeló por un corte.
  Duration? _frozenTurn;
  Timer? _nextHandTimer;
  final Set<Seat> _readyForNextHand = {};
  final Map<Seat, int> _missedTurns = {Seat.a: 0, Seat.b: 0};

  final Map<Seat, Timer> _reconnectTimers = {};
  final Map<Seat, DateTime> _disconnectedAt = {};
  late final Map<Seat, Duration> _reconnectBudget = {
    for (final s in Seat.values) s: config.reconnectBudget
  };

  bool _over = false;

  Seat seatOf(Session p) => _players[Seat.a] == p ? Seat.a : Seat.b;
  bool _isBot(Seat s) => !_players.containsKey(s);
  bool _isAway(Seat s) => !_isBot(s) && !_players[s]!.isConnected;

  // ---------------------------------------------------------------------------
  // Partida
  // ---------------------------------------------------------------------------

  void start() {
    _players.keys.forEach(_sendMatchStarted);
    _startHand();
    _players.keys.where(_isAway).forEach(disconnected);
  }

  void _startHand() {
    _nextHandTimer?.cancel();
    _nextHandTimer = null;
    _readyForNextHand.clear();
    final hand = _match.startHand();
    _startTurn();
    _broadcast(hand.log);
  }

  void act(Seat seat, GameAction action) {
    if (_over) return;
    final List<GameEvent> events;
    try {
      events = _match.apply(seat, action);
    } on IllegalActionException catch (e) {
      _players[seat]?.sendError(Protocol.illegalAction, e.message);
      return;
    }
    _missedTurns[seat] = 0;
    _afterAction(events);
  }

  void _afterAction(List<GameEvent> events) {
    _stopTurn();
    if (_match.isOver) {
      _broadcast(events);
      unawaited(_finish(_match.winner!, Protocol.endedByPoints));
      return;
    }
    if (_match.hand!.isFinished) {
      _nextHandTimer = Timer(config.nextHandDelay, _startHand);
    } else {
      _startTurn();
    }
    _broadcast(events);
  }

  void readyForNextHand(Seat seat) {
    if (_over || !_match.hand!.isFinished) return;
    _readyForNextHand.add(seat);
    if (_readyForNextHand.length == _players.length) _startHand();
  }

  void leave(Seat seat) =>
      unawaited(_finish(seat.other, Protocol.endedByLeaving));

  // ---------------------------------------------------------------------------
  // Reloj del turno
  // ---------------------------------------------------------------------------

  void _startTurn([Duration? time]) {
    _stopTurn();
    final seat = _match.hand!.toAct;
    if (seat == null) return;
    if (_isBot(seat)) {
      final think = config.botThinkTime * (1 + _random.nextDouble());
      _botTimer = Timer(think, () => _playBot(seat));
      return;
    }
    final left = time ?? config.turnTime;
    if (_isAway(seat)) {
      _frozenTurn = left; // corre el tiempo de reconexión, no el del turno
      return;
    }
    _turnDeadline = DateTime.now().add(left);
    _turnTimer = Timer(left, () => _onTurnExpired(seat));
  }

  void _playBot(Seat seat) =>
      act(seat, _bot.choose(HandView.of(_match.hand!, seat)));

  void _stopTurn() {
    _botTimer?.cancel();
    _turnTimer?.cancel();
    _turnTimer = null;
    _turnDeadline = null;
    _frozenTurn = null;
  }

  void _onTurnExpired(Seat seat) {
    final missed = _missedTurns[seat] = _missedTurns[seat]! + 1;
    if (missed >= config.maxMissedTurns) {
      unawaited(_finish(seat.other, Protocol.endedByInactivity));
      return;
    }
    _afterAction(_match.apply(seat, _match.hand!.timeoutAction()!));
  }

  int? get _turnMsLeft {
    final left = _turnDeadline?.difference(DateTime.now()) ?? _frozenTurn;
    return left == null ? null : max(0, left.inMilliseconds);
  }

  // ---------------------------------------------------------------------------
  // Cortes de conexión
  // ---------------------------------------------------------------------------

  void disconnected(Seat seat) {
    if (_over || _reconnectTimers.containsKey(seat)) return;
    if (_match.hand!.toAct == seat && _turnDeadline != null) {
      final left = Duration(milliseconds: _turnMsLeft!);
      _stopTurn();
      _frozenTurn = left;
    }
    final budget = _reconnectBudget[seat]!;
    final wait =
        budget < config.reconnectWindow ? budget : config.reconnectWindow;
    _disconnectedAt[seat] = DateTime.now();
    _reconnectTimers[seat] = Timer(wait,
        () => unawaited(_finish(seat.other, Protocol.endedByDisconnection)));
    _players[seat.other]?.send({
      'type': Protocol.opponentDisconnected,
      'msLeft': wait.inMilliseconds,
    });
  }

  void reconnected(Seat seat) {
    if (_over) return;
    final since = _disconnectedAt.remove(seat);
    _reconnectTimers.remove(seat)?.cancel();
    if (since != null) {
      final left = _reconnectBudget[seat]! - DateTime.now().difference(since);
      _reconnectBudget[seat] = left.isNegative ? Duration.zero : left;
      _players[seat.other]?.send({'type': Protocol.opponentReconnected});
    }
    final frozen = _frozenTurn;
    if (frozen != null && _match.hand!.toAct == seat) {
      // Un margen mínimo para ver la mesa antes de que se juegue sola.
      const least = Duration(seconds: 5);
      _startTurn(frozen < least ? least : frozen);
    }
    _sendMatchStarted(seat);
    _sendState(seat, snapshot: true);
  }

  // ---------------------------------------------------------------------------
  // Final
  // ---------------------------------------------------------------------------

  Future<void> _finish(Seat winner, String reason) async {
    if (_over) return;
    _over = true;
    _cancelTimers();
    var earned = 0;
    try {
      earned = await _retrying(
          () => store.settleMatch(matchId, winnerId: _players[winner]?.id));
    } catch (e) {
      log('No se pudo guardar el resultado de la partida $matchId: $e');
    }
    await _close(winner, reason, earned);
  }

  /// Corta la partida sin ganador (el servidor se apaga).
  Future<void> cancel() async {
    if (_over) return;
    _over = true;
    _cancelTimers();
    await _close(null, Protocol.endedByCancellation, 0);
  }

  Future<void> _close(Seat? winner, String reason, int earned) async {
    final coins = <Seat, int>{};
    try {
      for (final e in _players.entries) {
        coins[e.key] = await store.coinsOf(e.value.id);
      }
    } catch (e) {
      log('No se pudieron leer los saldos: $e');
    }
    for (final MapEntry(key: seat, value: player) in _players.entries) {
      player.table = null;
      player.send({
        'type': Protocol.matchEnded,
        'winner': winner?.name,
        'reason': reason,
        'earned': seat == winner ? earned : 0,
        if (coins[seat] != null) 'coins': coins[seat],
        'seeds': [
          for (final seed in _match.revealedSeeds)
            [for (final b in seed) b.toRadixString(16).padLeft(2, '0')].join()
        ],
      });
    }
    onClosed(this);
  }

  void _cancelTimers() {
    _stopTurn();
    _nextHandTimer?.cancel();
    for (final t in _reconnectTimers.values) {
      t.cancel();
    }
    _reconnectTimers.clear();
  }

  static Future<T> _retrying<T>(Future<T> Function() fn) async {
    for (var attempt = 1;; attempt++) {
      try {
        return await fn();
      } catch (_) {
        if (attempt == 4) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 250 << attempt));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Mensajes
  // ---------------------------------------------------------------------------

  void _sendMatchStarted(Seat seat) => _players[seat]!.send({
        'type': Protocol.matchStarted,
        'seat': seat.name,
        'opponentName': _players[seat.other]?.name ?? 'Bot',
        'opponentIsBot': _isBot(seat.other),
        'reward': reward,
      });

  void _broadcast(List<GameEvent> events) {
    for (final s in _players.keys) {
      _sendState(s, events: events);
    }
  }

  void _sendState(
    Seat seat, {
    List<GameEvent> events = const [],
    bool snapshot = false,
  }) =>
      _players[seat]!.send(Protocol.stateMessage(
        HandView.of(_match.hand!, seat),
        handNumber: _match.handNumber,
        events: events,
        snapshot: snapshot,
        turnMsLeft: _turnMsLeft,
      ));
}
