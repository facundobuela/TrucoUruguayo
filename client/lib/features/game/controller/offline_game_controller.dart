import 'dart:async';

import 'package:truco_core/truco_core.dart';

import 'game_controller.dart';
import 'table_presenter.dart';

/// Partida local contra el bot: ejecuta `truco_core` en el dispositivo.
///
/// El jugador local es siempre [Seat.a]; el bot es [Seat.b].
class OfflineGameController extends TablePresenter {
  OfflineGameController({
    HeuristicBot? bot,
    TrucoMatch Function()? matchFactory,
    this.botDelayMs = 900,
    super.roundShowMs,
    super.roundCollectMs,
    super.audio,
  }) : _bot = bot ?? HeuristicBot(),
       _matchFactory = matchFactory ?? (() => TrucoMatch()) {
    startNewMatch();
  }

  /// Espera antes de que el bot juegue (sensación de "pensar").
  final int botDelayMs;

  final HeuristicBot _bot;
  final TrucoMatch Function() _matchFactory;
  late TrucoMatch _match;

  bool _isBotThinking = false;
  Timer? _botTimer;

  static const Seat _me = Seat.a;
  static const Seat _opponent = Seat.b;

  // ---------------------------------------------------------------------------
  // Estado expuesto a la UI
  // ---------------------------------------------------------------------------

  @override
  HandView? get view {
    final hand = _match.hand;
    return hand == null ? null : HandView.of(hand, _me);
  }

  @override
  int get handNumber => _match.handNumber;

  @override
  bool get isMatchOver => _match.isOver;

  @override
  Seat? get matchWinner => _match.winner;

  @override
  bool get isPlayerTurn {
    final hand = _match.hand;
    return hand != null &&
        !hand.isFinished &&
        hand.toAct == _me &&
        !_isBotThinking &&
        roundPhase == RoundCollectPhase.none;
  }

  @override
  bool get isOpponentThinking => _isBotThinking;

  // ---------------------------------------------------------------------------
  // Ciclo de la partida
  // ---------------------------------------------------------------------------

  @override
  void startNewMatch() {
    _cancelPending();
    _match = _matchFactory();
    _match.startHand();
    statusMessage = 'Mano 1 iniciada. ¡Buena suerte!';
    notify();
    _checkBotTurn();
  }

  @override
  void startNextHand() {
    if (_match.isOver) return;
    // Un doble toque en "Siguiente Mano" llega con la mano nueva ya en juego:
    // hay que ignorarlo antes de cancelar el turno pendiente del bot.
    final hand = _match.hand;
    if (hand != null && !hand.isFinished) return;
    _cancelPending();
    _match.startHand();
    statusMessage = 'Mano ${_match.handNumber} iniciada.';
    notify();
    _checkBotTurn();
  }

  @override
  String? perform(GameAction action) {
    final hand = _match.hand;
    if (hand == null) return 'No hay una mano activa.';
    if (hand.isFinished) return 'La mano ya finalizó.';
    if (hand.toAct != _me) return 'No es tu turno.';
    if (roundPhase != RoundCollectPhase.none) {
      return 'Esperá: se están recogiendo las cartas.';
    }

    try {
      // Siempre a través de TrucoMatch para que se actualice el marcador.
      final events = _match.apply(_me, action);
      presentEvents(events);
      _checkBotTurn();
      return null;
    } on IllegalActionException catch (e) {
      return 'Acción no permitida: ${e.message}';
    }
  }

  @override
  void dispose() {
    _botTimer?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Turno del bot
  // ---------------------------------------------------------------------------

  /// Cancela temporizadores y globos pendientes (nueva partida / nueva mano).
  void _cancelPending() {
    _botTimer?.cancel();
    _botTimer = null;
    _isBotThinking = false;
    resetPresentation();
  }

  void _checkBotTurn() {
    final hand = _match.hand;
    if (hand == null || hand.isFinished || _match.isOver) return;

    if (hand.toAct == _opponent && !_isBotThinking) {
      _isBotThinking = true;
      notify();
      _scheduleBotMove(botDelayMs);
    }
  }

  void _scheduleBotMove(int delayMs) {
    _botTimer?.cancel();
    _botTimer = Timer(Duration(milliseconds: delayMs), () {
      if (isDisposed) return;
      // Esperar a que terminen los globos (para leer lo dicho) y a que se
      // despeje la mesa antes de jugar.
      if (bubbles.busy || roundPhase != RoundCollectPhase.none) {
        _scheduleBotMove(300);
        return;
      }
      final currentHand = _match.hand;
      if (currentHand != null &&
          currentHand.toAct == _opponent &&
          !currentHand.isFinished) {
        final botView = HandView.of(currentHand, _opponent);
        final action = _bot.choose(botView);
        final events = _match.apply(_opponent, action);
        presentEvents(events);
      }
      _isBotThinking = false;
      notify();
      _checkBotTurn();
    });
  }

  /// Mesa despejada: el bot puede abrir la próxima ronda.
  @override
  void onTableCleared() => _checkBotTurn();
}
