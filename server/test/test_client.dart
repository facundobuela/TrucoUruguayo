import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:truco_core/truco_core.dart';

typedef Message = Map<String, dynamic>;

/// Cliente de prueba conectado por WebSocket de verdad.
class TestClient {
  TestClient._(this._socket) {
    _socket.listen((data) {
      final message = jsonDecode(data as String) as Message;
      received.add(message);
      if (message['view'] != null) {
        view = HandView.fromJson(message['view'] as Message);
      }
      _changes.add(null);
      if (autoPlay) _play(message);
    }, onDone: () {
      closed = true;
      _changes.add(null);
    });
  }

  final WebSocket _socket;
  final List<Message> received = [];
  final _changes = StreamController<void>.broadcast();
  final _bot = HeuristicBot();
  int _read = 0;
  bool closed = false;

  /// Última vista recibida.
  HandView? view;

  /// Juega sola, decidiendo como el bot con lo que le manda el servidor.
  bool autoPlay = false;

  static Future<TestClient> connect(int port) async =>
      TestClient._(await WebSocket.connect('ws://127.0.0.1:$port/ws'));

  /// Conecta y se identifica. Devuelve el cliente y su WELCOME.
  static Future<(TestClient, Message)> login(
    int port, {
    String? token,
    String? name,
  }) async {
    final c = await connect(port);
    c.send({
      'type': Protocol.hello,
      if (token != null) 'token': token,
      if (name != null) 'name': name,
    });
    return (c, await c.next(Protocol.welcome));
  }

  void send(Message message) => _socket.add(jsonEncode(message));
  void sendRaw(Object data) => _socket.add(data);
  void act(GameAction action) => send(action.toJson());
  Future<void> close() => _socket.close();

  /// Espera el próximo mensaje de tipo [type] todavía no leído, salteando otros.
  Future<Message> next(String type) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (true) {
      while (_read < received.length) {
        final m = received[_read++];
        if (m['type'] == type) return m;
      }
      if (closed) throw StateError('Conexión cerrada esperando $type');
      final left = deadline.difference(DateTime.now());
      if (left.isNegative) {
        throw TimeoutException('No llegó $type; llegaron: '
            '${received.map((m) => m['type']).toList()}');
      }
      await _changes.stream.first.timeout(left, onTimeout: () {});
    }
  }

  Future<void> untilClosed() async {
    while (!closed) {
      await _changes.stream.first.timeout(const Duration(seconds: 10));
    }
  }

  void startAutoPlay() {
    autoPlay = true;
    final v = view;
    if (v != null) _playView(v);
  }

  void _play(Message m) {
    if (m['view'] != null) _playView(view!);
  }

  void _playView(HandView v) {
    if (v.matchWinner != null) return;
    if (v.finished) {
      send({'type': Protocol.nextHand});
    } else if (v.isMyTurn) {
      act(_bot.choose(v));
    }
  }
}
