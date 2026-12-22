import 'dart:convert';
import 'dart:io';

import 'package:truco_core/truco_core.dart';

import 'game_table.dart';

/// Un jugador presente en el servidor: conectado, o jugando aunque se le haya
/// cortado la conexión.
class Session {
  Session(this.id, this.name);

  final String id;
  String name;
  WebSocket? socket;
  GameTable? table;

  bool get isConnected => socket != null;

  void send(Map<String, dynamic> message) {
    final s = socket;
    if (s != null) sendTo(s, message);
  }

  void sendError(String code, String message) =>
      send(Protocol.errorMessage(code, message));

  /// Envía [message] salvo que la conexión se esté cerrando: en ese caso falla
  /// antes de avisar del corte, y el corte se atiende cuando llega.
  static void sendTo(WebSocket socket, Map<String, dynamic> message) {
    try {
      socket.add(jsonEncode(message));
    } on StateError {
      // Conexión cerrada.
    }
  }
}
