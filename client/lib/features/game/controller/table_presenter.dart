import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:truco_core/truco_core.dart';

import '../audio/game_audio.dart';
import '../audio/game_voices.dart';
import '../text/game_texts.dart';
import 'game_controller.dart';
import 'speech_bubbles.dart';

/// Lo que se ve y se oye de una partida, igual contra el bot local que online:
/// convierte los eventos del motor en globos de texto, voces, efectos, barra de
/// estado y la recogida de cada ronda.
abstract class TablePresenter extends GameController {
  TablePresenter({
    this.roundShowMs = 900,
    this.roundCollectMs = 400,
    GameAudio? audio,
  }) : _audio = audio ?? SilentGameAudio();

  /// Tiempo que se ven las dos cartas de una ronda resuelta antes de recogerlas.
  final int roundShowMs;

  /// Duración de la animación con la que las cartas viajan al mazo.
  final int roundCollectMs;

  final GameAudio _audio;
  final Random _rng = Random();
  final List<Timer> _sfxTimers = [];
  Timer? _collectTimer;
  RoundCollectPhase _roundPhase = RoundCollectPhase.none;
  int _collectedRounds = 0;
  bool _disposed = false;

  @protected
  late final SpeechBubbleQueue bubbles = SpeechBubbleQueue(
    onChanged: onBubblesChanged,
    onShow: _onBubbleShown,
  );

  @protected
  bool get isDisposed => _disposed;

  @override
  String statusMessage = '¡Bienvenido al Truco Uruguayo!';

  @override
  BubbleMsg? get activeBubble => bubbles.active;

  @override
  RoundCollectPhase get roundPhase => _roundPhase;

  @override
  int get collectedRounds => _collectedRounds;

  @override
  Duration get roundCollectDuration => Duration(milliseconds: roundCollectMs);

  @override
  bool get soundEnabled => !_audio.muted;

  @override
  void toggleSound() {
    _audio.muted = !_audio.muted;
    notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _collectTimer?.cancel();
    _cancelSfx();
    bubbles.dispose();
    super.dispose();
  }

  @protected
  void notify() {
    if (!_disposed) notifyListeners();
  }

  /// Apareció o desapareció un globo.
  @protected
  void onBubblesChanged() => notify();

  /// Se terminaron de recoger las cartas de una ronda.
  @protected
  void onTableCleared();

  /// Corta animaciones, globos y efectos pendientes (partida o mano nueva).
  /// [collectedRounds] son las rondas que ya no se dibujan.
  @protected
  void resetPresentation({int collectedRounds = 0}) {
    _collectTimer?.cancel();
    _collectTimer = null;
    _cancelSfx();
    _roundPhase = RoundCollectPhase.none;
    _collectedRounds = collectedRounds;
    bubbles.clear();
  }

  // ---------------------------------------------------------------------------
  // Eventos -> barra de estado y globos de texto
  // ---------------------------------------------------------------------------

  /// Presenta los eventos de una jugada. [view] ya debe estar actualizada.
  @protected
  void presentEvents(List<GameEvent> events) {
    final hand = view;
    if (hand == null) return;
    final me = hand.me;
    _announceEvents(events, hand);
    if (events.any((e) => e is RoundResolvedEvent)) _startRoundCollect();
    for (final e in events) {
      if (e is BetCalledEvent) {
        final who = e.seat == me ? 'Vos cantaste' : '$opponentLabel cantó';
        statusMessage = '$who: ${GameTexts.betName(e.bet)}';
      } else if (e is BetRespondedEvent) {
        final who = e.seat == me
            ? 'Vos respondiste'
            : '$opponentLabel respondió';
        statusMessage = '$who: ${GameTexts.betResponseName(e.response)}';
      } else if (e is PointsAwardedEvent) {
        final receiver = e.seat == me
            ? 'Vos'
            : opponentLabel.replaceFirst('El Bot', 'el Bot');
        statusMessage =
            '+${e.points} pts para $receiver (${GameTexts.pointsReason(e.reason)})';
      } else if (e is HandFinishedEvent) {
        final matchWinner = hand.matchWinner;
        final String result;
        if (e.winner != null) {
          result = e.winner == me
              ? '¡Ganaste la mano!'
              : '$opponentLabel ganó la mano.';
        } else if (matchWinner != null) {
          result = matchWinner == me
              ? '¡Llegaste a ${hand.targetPoints}!'
              : '$opponentLabel llegó a ${hand.targetPoints}';
        } else {
          result = 'Parda';
        }
        statusMessage = 'Fin de la mano. $result';
      }
    }
    notify();
  }

  /// Ronda resuelta: se muestran las dos cartas un momento, viajan al mazo y
  /// recién entonces se puede seguir jugando. La mesa nunca acumula cartas.
  void _startRoundCollect() {
    _collectTimer?.cancel();
    _roundPhase = RoundCollectPhase.showing;
    _collectTimer = Timer(Duration(milliseconds: roundShowMs), () {
      if (_disposed) return;
      _roundPhase = RoundCollectPhase.collecting;
      _audio.playSfx(GameSfx.cardsToDeck); // las cartas vuelven al mazo
      notify();
      _collectTimer = Timer(Duration(milliseconds: roundCollectMs), () {
        if (_disposed) return;
        _roundPhase = RoundCollectPhase.none;
        _collectedRounds = resolvedRounds(view);
        notify();
        onTableCleared();
      });
    });
  }

  @protected
  static int resolvedRounds(HandView? view) =>
      view?.table.where((r) => r.result != null).length ?? 0;

  /// Traduce los eventos de la jugada en globos de texto y sonidos.
  void _announceEvents(List<GameEvent> events, HandView hand) {
    final florBetAccepted = events.any((e) => e is FlorComparedEvent);
    for (final e in events) {
      if (e is CardPlayedEvent) {
        // Suena cuando la carta aterriza (el rival tarda más: se da vuelta).
        _sfxAfter(e.seat == hand.me ? 300 : 400, GameSfx.cardPlace);
      } else if (e is BetCalledEvent) {
        final envidos = hand.envidoSteps
            .where((s) => s.bet == BetCall.envido)
            .length;
        _say(e.seat, GameTexts.callPhrase(e.bet, envidoCount: envidos));
      } else if (e is BetRespondedEvent) {
        _say(
          e.seat,
          GameTexts.responsePhrase(
            e.response,
            _rng,
            toFlorBet: florBetAccepted,
          ),
        );
      } else if (e is EnvidoResolvedEvent) {
        // El mano canta su tanto; el pie lo iguala/supera o dice "son buenas".
        _say(hand.mano, 'Tengo ${e.manoPoints}');
        _say(
          hand.mano.other,
          e.piePoints == null ? 'Son buenas' : 'Tengo ${e.piePoints}',
        );
      } else if (e is FlorComparedEvent) {
        final manoScore = hand.mano == Seat.a ? e.scoreA : e.scoreB;
        final pieScore = hand.mano == Seat.a ? e.scoreB : e.scoreA;
        _say(hand.mano, 'Flor de $manoScore');
        _say(hand.mano.other, 'Flor de $pieScore');
      } else if (e is PointsAwardedEvent &&
          e.reason == PointsReason.irseAlMazo) {
        _audio.playSfx(GameSfx.cardsToDeck); // las cartas vuelven al mazo
        _say(e.seat.other, GameTexts.foldPhrase(_rng));
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Sonido
  // ---------------------------------------------------------------------------

  /// Dice [text] con globo de texto y, si tiene, con su voz. La duración del
  /// globo no baja de lo que dura el audio (más un pequeño margen).
  void _say(Seat seat, String text) {
    final voice = GameVoices.keyFor(text);
    final voiceMs = voice == null ? 0 : (GameVoices.durationMs(voice) ?? 0);
    bubbles.say(
      seat,
      text,
      voice: voice,
      minDurationMs: voiceMs == 0 ? 0 : voiceMs + 250,
    );
  }

  /// Suena la voz de un globo en el momento en que aparece.
  void _onBubbleShown(BubbleMsg msg) {
    final voice = msg.voice;
    if (voice != null) {
      _audio.playVoice(voice, fromPlayer: msg.seat == view?.me);
    }
  }

  /// Programa un efecto para dentro de [ms] (p. ej. cuando la carta aterriza).
  void _sfxAfter(int ms, GameSfx sfx) {
    late final Timer timer;
    timer = Timer(Duration(milliseconds: ms), () {
      _sfxTimers.remove(timer);
      if (!_disposed) _audio.playSfx(sfx);
    });
    _sfxTimers.add(timer);
  }

  void _cancelSfx() {
    for (final t in _sfxTimers) {
      t.cancel();
    }
    _sfxTimers.clear();
  }
}
