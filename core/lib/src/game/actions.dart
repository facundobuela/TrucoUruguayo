import '../models/card.dart';

/// Cantos que un jugador puede realizar. Subir una apuesta ("revirar") es
/// simplemente realizar el canto superior: no existe una respuesta REVIRAR.
enum BetCall {
  envido('ENVIDO'),
  realEnvido('REAL_ENVIDO'),
  faltaEnvido('FALTA_ENVIDO'),
  flor('FLOR'),
  conFlorEnvido('CON_FLOR_ENVIDO'),
  contraflorAlResto('CONTRAFLOR_AL_RESTO'),
  truco('TRUCO'),
  retruco('RETRUCO'),
  valeCuatro('VALE_CUATRO');

  final String wire;
  const BetCall(this.wire);

  static BetCall fromWire(String w) => BetCall.values.firstWhere(
      (b) => b.wire == w,
      orElse: () => throw FormatException('Canto inválido: $w'));

  bool get isEnvido =>
      this == envido || this == realEnvido || this == faltaEnvido;
  bool get isTruco => this == truco || this == retruco || this == valeCuatro;
  bool get isFlor => this == flor || isFlorBet;

  /// Apuestas entre dos jugadores que tienen flor.
  bool get isFlorBet => this == conFlorEnvido || this == contraflorAlResto;
}

/// Respuestas a un canto pendiente.
enum BetResponse {
  quiero('QUIERO'),
  noQuiero('NO_QUIERO'),
  conFlorMeAchico('CON_FLOR_ME_ACHICO');

  final String wire;
  const BetResponse(this.wire);

  static BetResponse fromWire(String w) => BetResponse.values.firstWhere(
      (b) => b.wire == w,
      orElse: () => throw FormatException('Respuesta inválida: $w'));
}

/// Acción de un jugador sobre la mano en curso.
sealed class GameAction {
  const GameAction();

  /// Representación para el protocolo WebSocket (ver docs/ARQUITECTURA.md).
  Map<String, dynamic> toJson();

  /// Interpreta una acción recibida por la red. Los datos vienen de un cliente
  /// no confiable: ante cualquier campo faltante, de otro tipo o inválido lanza
  /// siempre [FormatException] (nunca un `TypeError`).
  static GameAction fromJson(Map<String, dynamic> j) {
    switch (j['type']) {
      case 'PLAY_CARD':
        return PlayCardAction(TrucoCard.fromId(_string(j, 'cardId')));
      case 'CALL_BET':
        return CallAction(BetCall.fromWire(_string(j, 'betType')));
      case 'RESPOND_BET':
        return RespondAction(BetResponse.fromWire(_string(j, 'response')));
      case 'FOLD_HAND':
        return const FoldAction();
      default:
        throw FormatException('Acción desconocida: ${j['type']}');
    }
  }

  static String _string(Map<String, dynamic> j, String key) {
    final v = j[key];
    if (v is! String) throw FormatException('Falta o es inválido el campo $key');
    return v;
  }
}

final class PlayCardAction extends GameAction {
  final TrucoCard card;
  const PlayCardAction(this.card);

  @override
  Map<String, dynamic> toJson() => {'type': 'PLAY_CARD', 'cardId': card.id};

  @override
  bool operator ==(Object other) => other is PlayCardAction && other.card == card;
  @override
  int get hashCode => Object.hash('play', card);
  @override
  String toString() => 'Jugar $card';
}

final class CallAction extends GameAction {
  final BetCall bet;
  const CallAction(this.bet);

  @override
  Map<String, dynamic> toJson() => {'type': 'CALL_BET', 'betType': bet.wire};

  @override
  bool operator ==(Object other) => other is CallAction && other.bet == bet;
  @override
  int get hashCode => Object.hash('call', bet);
  @override
  String toString() => 'Cantar ${bet.wire}';
}

final class RespondAction extends GameAction {
  final BetResponse response;
  const RespondAction(this.response);

  @override
  Map<String, dynamic> toJson() =>
      {'type': 'RESPOND_BET', 'response': response.wire};

  @override
  bool operator ==(Object other) => other is RespondAction && other.response == response;
  @override
  int get hashCode => Object.hash('respond', response);
  @override
  String toString() => 'Responder ${response.wire}';
}

/// Irse al mazo.
final class FoldAction extends GameAction {
  const FoldAction();

  @override
  Map<String, dynamic> toJson() => {'type': 'FOLD_HAND'};

  @override
  bool operator ==(Object other) => other is FoldAction;
  @override
  int get hashCode => 'fold'.hashCode;
  @override
  String toString() => 'Irse al mazo';
}

/// Se lanza cuando un jugador intenta una acción que no es reglamentaria.
class IllegalActionException implements Exception {
  final String message;
  const IllegalActionException(this.message);
  @override
  String toString() => 'IllegalActionException: $message';
}
