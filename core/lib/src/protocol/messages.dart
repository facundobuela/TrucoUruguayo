import '../game/actions.dart';
import '../game/events.dart';
import '../game/view.dart';

/// Códecs de mensajes del protocolo cliente↔servidor (docs/ARQUITECTURA.md §3).
///
/// Todos los mensajes viajan como JSON con un campo `type`.
class Protocol {
  Protocol._();

  // ---- Cliente -> Servidor ----------------------------------------------------
  /// Primer mensaje obligatorio: `{token?, name?}`. Sin token crea una cuenta de
  /// invitado; con un token válido retoma la cuenta (y la partida en curso).
  static const hello = 'HELLO';

  /// El servidor lo contesta igual: así el cliente nota si se cortó.
  static const heartbeat = 'HEARTBEAT';

  /// Busca rival. Si no aparece nadie, el servidor pone un bot.
  static const quickMatch = 'QUICK_MATCH';
  static const cancelQueue = 'CANCEL_QUEUE';

  /// Sala privada con código: no da monedas.
  static const createRoom = 'CREATE_ROOM';
  static const joinRoom = 'JOIN_ROOM';

  /// Listo para la mano siguiente.
  static const nextHand = 'NEXT_HAND';

  /// Abandona la partida (la pierde).
  static const leaveMatch = 'LEAVE_MATCH';

  // ---- Servidor -> Cliente ----------------------------------------------------
  static const welcome = 'WELCOME';
  static const queueWaiting = 'QUEUE_WAITING';
  static const queueCancelled = 'QUEUE_CANCELLED';
  static const roomCreated = 'ROOM_CREATED';
  static const matchStarted = 'MATCH_STARTED';

  /// Eventos públicos ocurridos más la vista actualizada del destinatario.
  static const events = 'EVENTS';
  static const reconnectSnapshot = 'RECONNECT_SNAPSHOT';
  static const opponentDisconnected = 'OPPONENT_DISCONNECTED';
  static const opponentReconnected = 'OPPONENT_RECONNECTED';

  /// Fin de la partida. Incluye las semillas de las manos jugadas para verificar
  /// los repartos: recién al final, porque revelan las cartas no mostradas.
  static const matchEnded = 'MATCH_ENDED';
  static const error = 'ERROR';

  // ---- Motivos de MATCH_ENDED -------------------------------------------------
  static const endedByPoints = 'POINTS';

  /// Un jugador se fue, no volvió tras un corte o dejó de jugar.
  static const endedByLeaving = 'LEFT';
  static const endedByDisconnection = 'DISCONNECTED';
  static const endedByInactivity = 'INACTIVE';

  /// Se anuló sin ganador (p. ej. se reinicia el servidor).
  static const endedByCancellation = 'CANCELLED';

  // ---- Códigos de ERROR -------------------------------------------------------
  static const invalidToken = 'INVALID_TOKEN';
  static const replaced = 'REPLACED';
  static const illegalAction = 'ILLEGAL_ACTION';
  static const roomNotFound = 'ROOM_NOT_FOUND';
  static const busy = 'BUSY';
  static const badRequest = 'BAD_REQUEST';
  static const tooManyRequests = 'TOO_MANY_REQUESTS';
  static const serverError = 'SERVER_ERROR';

  /// `EVENTS` o `RECONNECT_SNAPSHOT` para el dueño de [view]. [view] ya está
  /// filtrada: sólo lleva las cartas de su destinatario.
  static Map<String, dynamic> stateMessage(
    HandView view, {
    required int handNumber,
    List<GameEvent> events = const [],
    bool snapshot = false,
    int? turnMsLeft,
  }) =>
      {
        'type': snapshot ? reconnectSnapshot : Protocol.events,
        'handNumber': handNumber,
        if (turnMsLeft != null) 'turnMsLeft': turnMsLeft,
        'events': [for (final e in events) e.toJson()],
        'view': view.toJson(),
      };

  static Map<String, dynamic> errorMessage(String code, String message) =>
      {'type': error, 'code': code, 'message': message};

  /// Interpreta un mensaje de acción del cliente. Devuelve null si [json] no
  /// es una acción de juego (p. ej. un HEARTBEAT o un mensaje de lobby).
  static GameAction? parseAction(Map<String, dynamic> json) {
    switch (json['type']) {
      case 'PLAY_CARD':
      case 'CALL_BET':
      case 'RESPOND_BET':
      case 'FOLD_HAND':
        return GameAction.fromJson(json);
      default:
        return null;
    }
  }
}
