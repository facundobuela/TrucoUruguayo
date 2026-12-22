import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:truco_client/app.dart';
import 'package:truco_client/features/game/presentation/game_screen.dart';
import 'package:truco_client/features/online/online_client.dart';
import 'package:truco_core/truco_core.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'helpers/memory_account_store.dart';

/// Servidor de mentira: la prueba decide qué contesta.
class _FakeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final _incoming = StreamController<dynamic>();
  final _outgoing = StreamController<dynamic>();
  final List<Map<String, dynamic>> sent = [];

  _FakeChannel() {
    _outgoing.stream.listen(
      (m) => sent.add(jsonDecode(m as String) as Map<String, dynamic>),
    );
  }

  void reply(Map<String, dynamic> m) => _incoming.add(jsonEncode(m));
  void drop() => _incoming.close();

  @override
  Stream<dynamic> get stream => _incoming.stream;
  @override
  WebSocketSink get sink => _FakeSink(_outgoing.sink);
  @override
  Future<void> get ready async {}
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  String? get protocol => null;
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._sink);
  final StreamSink<dynamic> _sink;
  @override
  void add(Object? data) => _sink.add(data);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<dynamic> stream) async {}
  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}
  @override
  Future<void> get done async {}
}

void main() {
  late List<_FakeChannel> channels;

  const welcome = {
    'type': Protocol.welcome,
    'playerId': 'x',
    'name': 'Un nombre largo',
    'coins': 14,
    'inMatch': false,
    'rewards': {'human': 2, 'bot': 1},
  };

  Future<void> openLobby(WidgetTester tester, {Size? size}) async {
    tester.view.physicalSize = size ?? const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    channels = [];
    await tester.pumpWidget(
      TrucoApp(
        createOnlineClient: () => OnlineClient(
          server: Uri.parse('ws://prueba/ws'),
          accounts: MemoryAccountStore(token: 't', name: 'Facu'),
          connect: (_) {
            channels.add(_FakeChannel());
            return channels.last;
          },
        ),
      ),
    );
    await tester.tap(find.text('Jugar'));
    await tester.pumpAndSettle();
    expect(find.text('Próximamente'), findsOneWidget); // sólo 2 vs 2
    await tester.tap(find.text('1 vs 1 contra jugador'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> reply(WidgetTester tester, Map<String, dynamic> m) async {
    channels.last.reply(m);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  }

  Map<String, dynamic> matchStarted({bool bot = false}) => {
    'type': Protocol.matchStarted,
    'seat': 'b',
    'opponentName': bot ? 'Bot' : 'Bea',
    'opponentIsBot': bot,
    'reward': bot ? 1 : 2,
  };

  Map<String, dynamic> firstHand() {
    final hand = TrucoMatch(firstMano: Seat.b).startHand();
    return Protocol.stateMessage(
      HandView.of(hand, Seat.b),
      handNumber: 1,
      events: hand.log,
      turnMsLeft: 30000,
    );
  }

  testWidgets('muestra el saldo y los premios, y busca rival', (tester) async {
    await openLobby(tester);
    expect(channels.single.sent.single, {
      'type': 'HELLO',
      'token': 't',
      'name': 'Facu',
    });
    await reply(tester, welcome);
    expect(find.text('14 monedas'), findsOneWidget);
    expect(
      find.textContaining('Ganás 2 monedas si le ganás a una persona'),
      findsOneWidget,
    );
    await tester.tap(find.text('Buscar rival'));
    expect(channels.single.sent.last, {'type': 'QUICK_MATCH'});
    await reply(tester, {'type': Protocol.queueWaiting});
    expect(find.text('Buscando rival...'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await reply(tester, {'type': Protocol.queueCancelled});
    expect(find.text('Buscar rival'), findsOneWidget);
  });

  testWidgets('crea una sala y muestra el código', (tester) async {
    await openLobby(tester);
    await reply(tester, welcome);
    await tester.tap(find.text('Crear sala'));
    await reply(tester, {'type': Protocol.roomCreated, 'code': 'AB2CD'});
    expect(find.text('AB2CD'), findsOneWidget);
  });

  testWidgets('muestra el error de un código que no existe', (tester) async {
    await openLobby(tester);
    await reply(tester, welcome);
    await tester.enterText(find.byType(TextField), 'zzzzz');
    await tester.ensureVisible(find.text('Entrar'));
    await tester.tap(find.text('Entrar'));
    expect(channels.single.sent.last, {'type': 'JOIN_ROOM', 'code': 'zzzzz'});
    await reply(
      tester,
      Protocol.errorMessage(Protocol.roomNotFound, 'No hay ninguna sala.'),
    );
    expect(find.text('No hay ninguna sala.'), findsOneWidget);
  });

  testWidgets('se juega, se ve el premio y se vuelve con el saldo nuevo', (
    tester,
  ) async {
    await openLobby(tester);
    await reply(tester, welcome);
    await reply(tester, matchStarted());
    await reply(tester, firstHand());
    expect(find.byType(GameScreen), findsOneWidget);
    expect(find.text('Bea'), findsOneWidget);
    expect(
      find.textContaining('Si ganás te llevás 2 monedas.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Reiniciar partida'), findsNothing);

    await tester.ensureVisible(find.text('Al Mazo'));
    await tester.pump();
    await tester.tap(find.text('Al Mazo'));
    expect(channels.single.sent.last, {'type': 'FOLD_HAND'});
    // Hasta que el servidor conteste no se puede jugar de nuevo.
    await tester.pump();
    expect(find.text('Al Mazo'), findsNothing);

    await reply(tester, {
      'type': Protocol.matchEnded,
      'winner': 'b',
      'reason': Protocol.endedByLeaving,
      'earned': 2,
      'coins': 16,
      'seeds': <String>[],
    });
    expect(find.text('¡GANASTE EL PARTIDO!'), findsOneWidget);
    expect(find.text('Bea abandonó.\nGanaste 2 monedas.'), findsOneWidget);
    expect(find.text('Nueva Partida'), findsNothing);
    await tester.tap(find.text('Volver al menú'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(GameScreen), findsNothing);
    expect(find.text('16 monedas'), findsOneWidget);
  });

  testWidgets('abandonar avisa que se pierde y se lo informa al servidor', (
    tester,
  ) async {
    await openLobby(tester);
    await reply(tester, welcome);
    await reply(tester, matchStarted(bot: true));
    await reply(tester, firstHand());
    expect(find.text('1 vs 1 contra el Bot'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Si te vas, perdés la partida.'), findsOneWidget);
    await tester.tap(find.text('Abandonar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(channels.single.sent.last, {'type': 'LEAVE_MATCH'});
    expect(find.byType(GameScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('si se corta reintenta solo y sigue en la mesa', (tester) async {
    await openLobby(tester);
    await reply(tester, welcome);
    await reply(tester, matchStarted());
    await reply(tester, firstHand());
    channels.last.drop();
    await tester.pump();
    await tester.pump();
    expect(find.text('Sin conexión. Reconectando...'), findsOneWidget);
    expect(find.text('Al Mazo'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(channels, hasLength(2));
    await reply(tester, {...welcome, 'inMatch': true});
    await reply(tester, matchStarted());
    await reply(tester, {...firstHand(), 'type': Protocol.reconnectSnapshot});
    expect(find.text('Al Mazo'), findsOneWidget);
    expect(find.byType(GameScreen), findsOneWidget);
  });

  testWidgets('consulta cada tanto si la conexión sigue viva', (tester) async {
    await openLobby(tester);
    await reply(tester, welcome);
    expect(channels, hasLength(1));
    await tester.pump(const Duration(seconds: 6));
    expect(channels.single.sent.last, {'type': 'HEARTBEAT'});
  });
}
