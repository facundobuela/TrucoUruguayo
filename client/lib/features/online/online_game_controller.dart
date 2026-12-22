import 'dart:async';

import 'package:truco_core/truco_core.dart';

import '../game/controller/game_controller.dart';
import '../game/controller/table_presenter.dart';

/// Estado de la mesa que manda el servidor después de cada jugada.
class OnlineTableState {
  const OnlineTableState({
    required this.view,
    required this.handNumber,
    this.events = const [],
    this.turnLeft,
  });

  final HandView view;
  final int handNumber;
  final List<GameEvent> events;
  final Duration? turnLeft;

  factory OnlineTableState.fromJson(Map<String, dynamic> j) => OnlineTableState(
    view: HandView.fromJson(j['view'] as Map<String, dynamic>),
    handNumber: j['handNumber'] as int,
    events: [
      for (final e in j['events'] as List)
        GameEvent.fromJson(e as Map<String, dynamic>),
    ],
    turnLeft: j['turnMsLeft'] == null
        ? null
        : Duration(milliseconds: j['turnMsLeft'] as int),
  );
}

class OnlineMatchResult {
  const OnlineMatchResult({
    required this.winner,
    required this.reason,
    this.earned = 0,
    this.coins,
  });

  final Seat? winner;
  final String reason;
  final int earned;
  final int? coins;

  factory OnlineMatchResult.fromJson(Map<String, dynamic> j) =>
      OnlineMatchResult(
        winner: j['winner'] == null
            ? null
            : Seat.fromName(j['winner'] as String),
        reason: j['reason'] as String,
        earned: j['earned'] as int,
        coins: j['coins'] as int?,
      );
}

/// Partida online: muestra lo que decide el servidor y le manda las jugadas.
///
/// Los estados que llegan mientras todavía se ve la jugada anterior esperan su
/// turno en una cola, para que nada se pise en pantalla.
class OnlineGameController extends TablePresenter {
  OnlineGameController({
    required this._send,
    required this.opponentName,
    required this.opponentIsBot,
    this.reward = 0,
    super.audio,
    super.roundShowMs,
    super.roundCollectMs,
  }) {
    statusMessage = reward > 0
        ? 'Si ganás te llevás ${_coins(reward)}.'
        : 'Partida contra $opponentName';
  }

  final void Function(Map<String, dynamic> message) _send;

  @override
  final String opponentName;
  final bool opponentIsBot;

  /// Monedas para quien gane.
  final int reward;

  final List<OnlineTableState> _pending = [];
  HandView? _view;
  int _handNumber = 0;
  OnlineMatchResult? _result;

  /// Ya se mandó una jugada y falta la respuesta del servidor.
  bool _awaitingServer = false;
  bool _askedNextHand = false;

  bool _online = true;
  bool _replaced = false;
  DateTime? _opponentBackBy;
  DateTime? _turnEnds;
  Timer? _clock;

  static String _coins(int n) => n == 1 ? '1 moneda' : '$n monedas';

  // ---------------------------------------------------------------------------
  // Mensajes del servidor
  // ---------------------------------------------------------------------------

  void receive(OnlineTableState state, {bool snapshot = false}) {
    // El reloj corre desde que llega el estado, no desde que se muestra.
    _setTurnClock(state.turnLeft);
    if (snapshot) {
      // Al reconectarse se muestra directamente cómo está la mesa ahora.
      _online = true;
      _pending.clear();
      _awaitingServer = false;
      resetPresentation(
        collectedRounds: TablePresenter.resolvedRounds(state.view),
      );
      _apply(state);
      return;
    }
    _pending.add(state);
    _applyPending();
  }

  void ended(OnlineMatchResult result) {
    _result = result;
    _stopClock();
    notify();
  }

  /// La partida terminó mientras no había conexión.
  void endedWhileAway() {
    if (isMatchOver) return;
    _pending.clear();
    resetPresentation();
    ended(
      const OnlineMatchResult(
        winner: null,
        reason: Protocol.endedByDisconnection,
      ),
    );
  }

  void connectionLost() {
    if (isMatchOver) return;
    _online = false;
    _awaitingServer = false;
    _stopClock();
    notify();
  }

  void connectionReplaced() {
    _replaced = true;
    connectionLost();
  }

  /// El rival se cortó y se lo espera [waitFor], o volvió (`null`).
  void opponentConnection({required Duration? waitFor}) {
    _opponentBackBy = waitFor == null ? null : DateTime.now().add(waitFor);
    _updateClock();
    notify();
  }

  /// El servidor no aceptó la última jugada.
  void rejected(String message) {
    _awaitingServer = false;
    statusMessage = 'Acción no permitida: $message';
    notify();
  }

  // ---------------------------------------------------------------------------
  // Cola de estados
  // ---------------------------------------------------------------------------

  bool get _tableBusy => bubbles.busy || roundPhase != RoundCollectPhase.none;

  void _applyPending() {
    while (!isDisposed && _pending.isNotEmpty) {
      // Lo que uno mismo jugó se ve enseguida, aunque quede algún globo.
      final canShow =
          !_tableBusy ||
          (_awaitingServer && roundPhase == RoundCollectPhase.none);
      if (!canShow) return;
      _apply(_pending.removeAt(0));
    }
  }

  void _apply(OnlineTableState state) {
    if (state.handNumber != _handNumber) {
      if (_handNumber != 0) {
        statusMessage = 'Mano ${state.handNumber} iniciada.';
      }
      _handNumber = state.handNumber;
      _askedNextHand = false;
      resetPresentation(
        collectedRounds: TablePresenter.resolvedRounds(state.view),
      );
    }
    _awaitingServer = false;
    _view = state.view;
    presentEvents(state.events);
  }

  @override
  void onBubblesChanged() {
    super.onBubblesChanged();
    _applyPending();
  }

  @override
  void onTableCleared() => _applyPending();

  // ---------------------------------------------------------------------------
  // Relojes
  // ---------------------------------------------------------------------------

  void _setTurnClock(Duration? left) {
    _turnEnds = left == null ? null : DateTime.now().add(left);
    _updateClock();
  }

  void _updateClock() {
    final needed =
        !isDisposed && (_turnEnds != null || _opponentBackBy != null);
    if (!needed) {
      _clock?.cancel();
      _clock = null;
    } else {
      _clock ??= Timer.periodic(const Duration(seconds: 1), (_) => notify());
    }
  }

  void _stopClock() {
    _turnEnds = null;
    _opponentBackBy = null;
    _updateClock();
  }

  static int _secondsUntil(DateTime t) {
    final ms = t.difference(DateTime.now()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  // ---------------------------------------------------------------------------
  // Estado expuesto a la UI
  // ---------------------------------------------------------------------------

  @override
  HandView? get view => _view;

  @override
  int get handNumber => _handNumber;

  @override
  bool get isMatchOver =>
      _pending.isEmpty && (_result != null || _view?.matchWinner != null);

  @override
  Seat? get matchWinner =>
      _result == null ? _view?.matchWinner : _result!.winner;

  bool get _inPlay => !isMatchOver && _result == null && _view != null;

  @override
  bool get isPlayerTurn =>
      _inPlay &&
      _online &&
      !_awaitingServer &&
      _pending.isEmpty &&
      _view!.isMyTurn &&
      !_view!.finished &&
      roundPhase == RoundCollectPhase.none;

  @override
  bool get isOpponentThinking =>
      _inPlay &&
      _notice == null &&
      !_tableBusy &&
      _pending.isEmpty &&
      _view!.toAct == _view!.me.other;

  @override
  String get opponentLabel => opponentIsBot ? 'El Bot' : opponentName;

  /// Aviso de conexión, que tiene prioridad sobre el último hecho de la mesa.
  String? get _notice {
    if (isMatchOver) return null;
    if (_replaced) return 'Tu cuenta se abrió en otro dispositivo';
    if (!_online) return 'Sin conexión. Reconectando...';
    final backBy = _opponentBackBy;
    if (backBy != null) {
      return '$opponentName perdió la conexión · ${_secondsUntil(backBy)} s';
    }
    return null;
  }

  @override
  String get statusMessage => _notice ?? super.statusMessage;

  @override
  int? get turnSecondsLeft {
    final ends = _turnEnds;
    return ends == null || !_inPlay || _notice != null || _view!.finished
        ? null
        : _secondsUntil(ends);
  }

  @override
  String? get matchResultDetail {
    final r = _result;
    if (r == null) return null;
    final won = r.winner != null && r.winner == _view?.me;
    final reason = switch (r.reason) {
      Protocol.endedByLeaving => won ? '$opponentLabel abandonó.' : null,
      Protocol.endedByDisconnection when r.winner == null =>
        'La partida terminó mientras no tenías conexión.',
      Protocol.endedByDisconnection =>
        won ? '$opponentLabel perdió la conexión.' : null,
      Protocol.endedByInactivity =>
        won
            ? '$opponentLabel dejó de jugar.'
            : 'Pasaron varios turnos sin que jugaras.',
      Protocol.endedByCancellation => 'El servidor se reinició.',
      _ => null,
    };
    final prize = r.earned > 0 ? 'Ganaste ${_coins(r.earned)}.' : null;
    final text = [?reason, ?prize].join('\n');
    return text.isEmpty ? null : text;
  }

  @override
  bool get canStartNewMatch => false;

  @override
  void startNewMatch() {}

  @override
  bool get isWaitingNextHand => _askedNextHand;

  @override
  void startNextHand() {
    if (_askedNextHand || !_online || !(_view?.finished ?? false)) return;
    _askedNextHand = true;
    _send({'type': Protocol.nextHand});
    notify();
  }

  @override
  String get leaveWarning => 'Si te vas, perdés la partida.';

  @override
  void leaveMatch() {
    if (!isMatchOver) _send({'type': Protocol.leaveMatch});
  }

  @override
  String? perform(GameAction action) {
    if (!isPlayerTurn) return 'No es tu turno.';
    if (!_view!.legalActions.contains(action)) return 'Acción no permitida.';
    _awaitingServer = true;
    _send(action.toJson());
    notify();
    return null;
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }
}
