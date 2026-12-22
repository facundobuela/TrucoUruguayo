import 'package:flutter/foundation.dart';
import 'package:truco_core/truco_core.dart';

import 'speech_bubbles.dart';

/// Fase de la animación con la que se recogen al mazo las cartas de una ronda.
enum RoundCollectPhase {
  /// No hay cartas esperando ser recogidas.
  none,

  /// Ronda recién resuelta: se ven las dos cartas y quién ganó.
  showing,

  /// Las cartas viajan al mazo.
  collecting,
}

/// Contrato entre la pantalla de juego y quien la alimenta.
///
/// Lo implementan `OfflineGameController` (motor local + bot) y
/// `OnlineGameController` (servidor autoritativo). La UI sólo conoce este
/// contrato y la [HandView] filtrada (nunca las cartas del rival).
abstract class GameController extends ChangeNotifier {
  /// Vista de la mano en curso para el jugador local, o `null` si no empezó.
  HandView? get view;

  /// Número de la mano dentro de la partida (1, 2, ...).
  int get handNumber;

  bool get isMatchOver;

  /// Ganador de la partida; `null` si no terminó o si se anuló.
  Seat? get matchWinner;

  /// Aclaración para el cartel final (p. ej. las monedas ganadas).
  String? get matchResultDetail => null;

  /// Nombre del rival para el marcador.
  String get opponentName => 'Bot (IA)';

  /// Nombre del rival al empezar una frase ("El Bot cantó...").
  String get opponentLabel => 'El Bot';

  /// Segundos que quedan para jugar, o `null` si el turno no tiene límite.
  int? get turnSecondsLeft => null;

  /// `true` si el jugador local debe actuar ahora.
  bool get isPlayerTurn;

  /// `true` mientras el rival "piensa" su jugada.
  bool get isOpponentThinking;

  /// Último hecho relevante, para la barra de estado.
  String get statusMessage;

  /// Globo de texto que se está mostrando (null si no hay).
  BubbleMsg? get activeBubble;

  /// Fase de recogida de la última ronda resuelta. Mientras no sea
  /// [RoundCollectPhase.none] nadie puede jugar: la mesa se está despejando.
  RoundCollectPhase get roundPhase;

  /// Cantidad de rondas de la mano en curso que ya se recogieron al mazo y no
  /// deben dibujarse más sobre la mesa.
  int get collectedRounds;

  /// Duración de la animación con la que las cartas viajan al mazo.
  Duration get roundCollectDuration;

  /// `true` si el sonido (efectos y voces) está activado.
  bool get soundEnabled;

  /// Activa o silencia el sonido.
  void toggleSound();

  /// Realiza una acción del jugador local. Devuelve `null` si se aplicó, o un
  /// mensaje de error legible si no era reglamentaria.
  String? perform(GameAction action);

  /// `true` si se puede empezar otra partida desde la mesa.
  bool get canStartNewMatch => true;
  void startNewMatch();
  void startNextHand();

  /// `true` si ya se pidió la mano siguiente y falta que el rival la acepte.
  bool get isWaitingNextHand => false;

  /// Qué se pierde al abandonar la partida.
  String get leaveWarning => 'Se perderá el progreso de esta partida.';

  /// El jugador confirmó que abandona la partida en curso.
  void leaveMatch() {}
}
