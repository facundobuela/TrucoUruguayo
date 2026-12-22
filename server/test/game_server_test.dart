import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:truco_core/truco_core.dart';
import 'package:truco_server/truco_server.dart';

import 'test_client.dart';

/// Configuración para pruebas: los clientes automáticos juegan más rápido de lo
/// que se le permite a una conexión real.
ServerConfig fast({
  Duration turnTime = const Duration(seconds: 30),
  Duration nextHandDelay = const Duration(seconds: 10),
  Duration reconnectWindow = const Duration(seconds: 45),
  Duration reconnectBudget = const Duration(seconds: 120),
  Duration botFallbackDelay = const Duration(seconds: 20),
  int maxNewAccountsPerHour = 20,
  int maxMatchesPerPair = 5,
  int maxBotRewardsPerDay = 10,
}) =>
    ServerConfig(
      port: 0,
      maxMessagesPerSecond: 100000,
      botThinkTime: Duration.zero,
      turnTime: turnTime,
      nextHandDelay: nextHandDelay,
      reconnectWindow: reconnectWindow,
      reconnectBudget: reconnectBudget,
      botFallbackDelay: botFallbackDelay,
      maxNewAccountsPerHour: maxNewAccountsPerHour,
      maxMatchesPerPair: maxMatchesPerPair,
      maxBotRewardsPerDay: maxBotRewardsPerDay,
    );

void main() {
  late MemoryStore store;
  late GameServer server;

  Future<void> startServer([ServerConfig? config]) async {
    store = MemoryStore();
    server = GameServer(
      config: config ?? fast(),
      store: store,
      log: (_) {},
    );
    await server.start();
    addTearDown(server.stop);
  }

  Future<(TestClient, TestClient)> pair(
      {String nameA = 'Ana', String nameB = 'Bea'}) async {
    final (a, _) = await TestClient.login(server.port, name: nameA);
    final (b, _) = await TestClient.login(server.port, name: nameB);
    a.send({'type': Protocol.quickMatch});
    await a.next(Protocol.queueWaiting);
    b.send({'type': Protocol.quickMatch});
    await a.next(Protocol.events);
    await b.next(Protocol.events);
    return (a, b);
  }

  (TestClient, TestClient) byTurn(TestClient a, TestClient b) =>
      a.view!.isMyTurn ? (a, b) : (b, a);

  group('Cuenta', () {
    test('crea un invitado y lo reconoce por su token', () async {
      await startServer();
      final (a, welcome) =
          await TestClient.login(server.port, name: '  <b>Facu</b>  ');
      expect(welcome['name'], 'bFacub');
      expect(welcome['coins'], 0);
      await a.close();

      final (_, again) = await TestClient.login(server.port,
          token: welcome['token'] as String);
      expect(again['playerId'], welcome['playerId']);
      expect(again['name'], 'bFacub');
      expect(again.containsKey('token'), false);
    });

    test('rechaza un token inventado', () async {
      await startServer();
      final c = await TestClient.connect(server.port);
      c.send({'type': Protocol.hello, 'token': 'x'});
      expect((await c.next(Protocol.error))['code'], Protocol.invalidToken);
    });

    test('limita las cuentas nuevas por red', () async {
      await startServer(fast(maxNewAccountsPerHour: 2));
      await TestClient.login(server.port);
      await TestClient.login(server.port);
      final c = await TestClient.connect(server.port);
      c.send({'type': Protocol.hello});
      expect((await c.next(Protocol.error))['code'], Protocol.tooManyRequests);
    });

    test('una segunda conexión de la cuenta reemplaza a la primera', () async {
      await startServer();
      final (first, welcome) = await TestClient.login(server.port);
      await TestClient.login(server.port, token: welcome['token'] as String);
      expect((await first.next(Protocol.error))['code'], Protocol.replaced);
      await first.untilClosed();
    });
  });

  group('Mensajes inválidos', () {
    test('responde con un error y sigue funcionando', () async {
      await startServer();
      final (c, _) = await TestClient.login(server.port);
      for (final data in <Object>[
        'no es json',
        '[]',
        [1, 2, 3],
        '{"type":"NADA"}',
        '{"type":"JOIN_ROOM"}',
        jsonEncode({'type': 'HEARTBEAT', 'x': 'x' * 5000}),
      ]) {
        c.sendRaw(data);
        expect((await c.next(Protocol.error))['code'], Protocol.badRequest,
            reason: '$data');
      }
      c.send({'type': Protocol.createRoom});
      await c.next(Protocol.roomCreated);
    });

    test('corta a quien manda demasiados mensajes', () async {
      await startServer(const ServerConfig(port: 0));
      final (c, _) = await TestClient.login(server.port);
      for (var i = 0; i < 60; i++) {
        c.send({'type': Protocol.heartbeat});
      }
      await c.untilClosed();
    });

    test('hay que identificarse antes de jugar', () async {
      await startServer();
      final c = await TestClient.connect(server.port);
      c.send({'type': Protocol.quickMatch});
      expect((await c.next(Protocol.error))['code'], Protocol.badRequest);
    });
  });

  group('Partida', () {
    test('se juega entera y los dos ven el mismo resultado', () async {
      await startServer();
      final (a, b) = await pair();
      a.startAutoPlay();
      b.startAutoPlay();
      final endA = await a.next(Protocol.matchEnded);
      final endB = await b.next(Protocol.matchEnded);
      expect(endA['reason'], Protocol.endedByPoints);
      expect(endA['winner'], endB['winner']);
      expect(a.view!.matchWinner!.name, endA['winner']);
      expect(a.view!.me, b.view!.me.other);
      expect(a.view!.scoreA, b.view!.scoreA);

      // Cada reparto se puede verificar con lo publicado al empezar la mano.
      final commitments = [
        for (final m in a.received)
          for (final e in (m['events'] as List? ?? const []))
            if ((e as Map)['type'] == 'HAND_STARTED') e['deckCommitment']
      ];
      final seeds = [
        for (final hex in endA['seeds'] as List)
          [
            for (var i = 0; i < 64; i += 2)
              int.parse((hex as String).substring(i, i + 2), radix: 16)
          ]
      ];
      expect([for (final s in seeds) Deck.commitment(s)], commitments);
    });

    test('nunca manda las cartas del rival ni la semilla en juego', () async {
      await startServer();
      final (a, b) = await pair();
      final toA = jsonEncode(a.received);
      for (final c in b.view!.myCards) {
        expect(toA.contains('"${c.id}"'), false);
      }
      expect(toA.contains('seed'), false);
    });

    test('rechaza jugar fuera de turno o con cartas ajenas', () async {
      await startServer();
      final (a, b) = await pair();
      final (turn, waiting) = byTurn(a, b);
      waiting.act(PlayCardAction(waiting.view!.myCards.first));
      expect(
          (await waiting.next(Protocol.error))['code'], Protocol.illegalAction);
      turn.act(PlayCardAction(waiting.view!.myCards.first));
      expect((await turn.next(Protocol.error))['code'], Protocol.illegalAction);
    });

    test('sala con código: juegan esos dos y el código se gasta', () async {
      await startServer();
      final (a, _) = await TestClient.login(server.port, name: 'Ana');
      final (b, _) = await TestClient.login(server.port, name: 'Bea');
      final (c, _) = await TestClient.login(server.port, name: 'Cata');
      a.send({'type': Protocol.createRoom});
      final code = (await a.next(Protocol.roomCreated))['code'] as String;
      b.send({'type': Protocol.joinRoom, 'code': ' ${code.toLowerCase()} '});
      expect((await a.next(Protocol.matchStarted))['opponentName'], 'Bea');
      expect((await b.next(Protocol.matchStarted))['opponentName'], 'Ana');
      c.send({'type': Protocol.joinRoom, 'code': code});
      expect((await c.next(Protocol.error))['code'], Protocol.roomNotFound);
    });

    test('quien cancela la búsqueda no es emparejado', () async {
      await startServer();
      final (a, _) = await TestClient.login(server.port);
      final (b, _) = await TestClient.login(server.port);
      a.send({'type': Protocol.quickMatch});
      a.send({'type': Protocol.cancelQueue});
      await a.next(Protocol.queueCancelled);
      b.send({'type': Protocol.quickMatch});
      await b.next(Protocol.queueWaiting);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(b.received.any((m) => m['type'] == Protocol.matchStarted), false);
    });

    test('muchos buscando a la vez: cada uno queda en una sola mesa', () async {
      await startServer();
      final clients = [
        for (var i = 0; i < 10; i++)
          (await TestClient.login(server.port, name: 'J$i')).$1
      ];
      for (final c in clients) {
        c.send({'type': Protocol.quickMatch});
      }
      final rivals = [
        for (final c in clients)
          (await c.next(Protocol.matchStarted))['opponentName'] as String
      ];
      expect(rivals.toSet(), hasLength(10));
      for (final c in clients) {
        expect(c.received.where((m) => m['type'] == Protocol.matchStarted),
            hasLength(1));
      }
    });
  });

  group('Tiempos y cortes', () {
    test('si no juega se juega solo, y a la tercera vez pierde', () async {
      await startServer(fast(
        turnTime: Duration(milliseconds: 60),
        nextHandDelay: Duration(milliseconds: 20),
      ));
      final (a, b) = await pair();
      a.startAutoPlay();
      final end = await a.next(Protocol.matchEnded);
      expect(end['reason'], Protocol.endedByInactivity);
      expect(end['winner'], a.view!.me.name);
      await b.next(Protocol.matchEnded);
    });

    test('al volver retoma la misma mano y el rival se entera', () async {
      await startServer();
      final (a, tokenA) = await TestClient.login(server.port);
      final (b, _) = await TestClient.login(server.port);
      a.send({'type': Protocol.quickMatch});
      await a.next(Protocol.queueWaiting);
      b.send({'type': Protocol.quickMatch});
      await a.next(Protocol.events);
      final cards = a.view!.myCards;
      await a.close();
      await b.next(Protocol.opponentDisconnected);

      final (again, welcome) =
          await TestClient.login(server.port, token: tokenA['token'] as String);
      expect(welcome['inMatch'], true);
      await again.next(Protocol.matchStarted);
      await again.next(Protocol.reconnectSnapshot);
      expect(again.view!.myCards, cards);
      await b.next(Protocol.opponentReconnected);
      again.startAutoPlay();
      b.startAutoPlay();
      expect((await b.next(Protocol.matchEnded))['reason'],
          Protocol.endedByPoints);
    });

    test('el reloj del turno se congela durante el corte', () async {
      await startServer(fast(turnTime: Duration(milliseconds: 150)));
      final (a, b) = await pair();
      final (turn, waiting) = byTurn(a, b);
      await turn.close();
      await waiting.next(Protocol.opponentDisconnected);
      final before = waiting.received.length;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(waiting.received, hasLength(before));
    });

    test('si no vuelve a tiempo pierde', () async {
      await startServer(fast(reconnectWindow: Duration(milliseconds: 80)));
      final (a, b) = await pair();
      await a.close();
      final end = await b.next(Protocol.matchEnded);
      expect(end['reason'], Protocol.endedByDisconnection);
      expect(end['winner'], b.view!.me.name);
    });

    test('cortarse muchas veces agota el tiempo total', () async {
      await startServer(fast(
        reconnectBudget: Duration(milliseconds: 250),
      ));
      final (a, welcome) = await TestClient.login(server.port);
      final (b, _) = await TestClient.login(server.port);
      a.send({'type': Protocol.quickMatch});
      b.send({'type': Protocol.quickMatch});
      await a.next(Protocol.events);
      await a.close();
      await b.next(Protocol.opponentDisconnected);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final (again, _) = await TestClient.login(server.port,
          token: welcome['token'] as String);
      await again.close();
      final left = (await b.next(Protocol.opponentDisconnected))['msLeft'];
      expect(left, lessThan(110));
      expect((await b.next(Protocol.matchEnded))['reason'],
          Protocol.endedByDisconnection);
    });
  });

  group('Monedas', () {
    test('ganarle a una persona paga; perder no quita nada', () async {
      await startServer();
      final (a, b) = await pair();
      a.startAutoPlay();
      b.startAutoPlay();
      final endA = await a.next(Protocol.matchEnded);
      final endB = await b.next(Protocol.matchEnded);
      final aWon = endA['winner'] == a.view!.me.name;
      for (final (end, won) in [(endA, aWon), (endB, !aWon)]) {
        expect(end['earned'], won ? 2 : 0);
        expect(end['coins'], won ? 2 : 0);
      }
    });

    test('si el rival abandona, cobra quien se quedó', () async {
      await startServer();
      final (a, b) = await pair();
      a.send({'type': Protocol.leaveMatch});
      final endA = await a.next(Protocol.matchEnded);
      expect(endA['reason'], Protocol.endedByLeaving);
      expect(endA['coins'], 0);
      expect((await b.next(Protocol.matchEnded))['coins'], 2);
    });

    test('las salas con código no dan monedas', () async {
      await startServer();
      final (a, _) = await TestClient.login(server.port);
      final (b, _) = await TestClient.login(server.port);
      a.send({'type': Protocol.createRoom});
      final code = (await a.next(Protocol.roomCreated))['code'];
      b.send({'type': Protocol.joinRoom, 'code': code});
      expect((await b.next(Protocol.matchStarted))['reward'], 0);
      a.send({'type': Protocol.leaveMatch});
      expect((await b.next(Protocol.matchEnded))['coins'], 0);
    });

    test('la misma pareja tiene un tope diario en la búsqueda', () async {
      await startServer(fast(maxMatchesPerPair: 1));
      final (a, b) = await pair();
      a.send({'type': Protocol.leaveMatch});
      await a.next(Protocol.matchEnded);
      await b.next(Protocol.matchEnded);
      for (final c in [a, b]) {
        c.send({'type': Protocol.quickMatch});
        await c.next(Protocol.queueWaiting);
      }
      // Un tercero sí puede jugar con el que espera.
      final (c, _) = await TestClient.login(server.port, name: 'Cata');
      c.send({'type': Protocol.quickMatch});
      await c.next(Protocol.matchStarted);
      expect((await a.next(Protocol.matchStarted))['opponentName'], 'Cata');
      expect(b.received.where((m) => m['type'] == Protocol.matchStarted),
          hasLength(1));
    });
  });

  group('Bot', () {
    ServerConfig quickBot({int maxBotRewardsPerDay = 10}) => fast(
          botFallbackDelay: const Duration(milliseconds: 50),
          maxBotRewardsPerDay: maxBotRewardsPerDay,
        );

    /// Juega partidas hasta ganar una y devuelve su inicio y su final.
    Future<(Message, Message)> winOne(TestClient c) async {
      c.startAutoPlay();
      while (true) {
        c.send({'type': Protocol.quickMatch});
        final start = await c.next(Protocol.matchStarted);
        final end = await c.next(Protocol.matchEnded);
        if (end['winner'] == start['seat']) return (start, end);
        expect(end['earned'], 0);
      }
    }

    test('si no aparece nadie juega contra el bot, y paga menos', () async {
      await startServer(quickBot());
      final (c, welcome) = await TestClient.login(server.port);
      expect(welcome['rewards'], {'human': 2, 'bot': 1});
      final (start, end) = await winOne(c);
      expect(start['opponentIsBot'], true);
      expect(start['reward'], 1);
      expect(end['earned'], 1);
      expect(end['coins'], 1);
    });

    test('pasado el tope diario se juega igual, sin premio', () async {
      await startServer(quickBot(maxBotRewardsPerDay: 1));
      final (c, _) = await TestClient.login(server.port);
      await winOne(c);
      final (start, end) = await winOne(c);
      expect(start['reward'], 0);
      expect(end['coins'], 1);
    });

    test('si aparece una persona a tiempo no hay bot', () async {
      await startServer(
          fast(botFallbackDelay: const Duration(milliseconds: 300)));
      final (a, b) = await pair();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      for (final c in [a, b]) {
        final starts =
            c.received.where((m) => m['type'] == Protocol.matchStarted);
        expect(starts.single['opponentIsBot'], false);
      }
    });

    test('cancelar la búsqueda también cancela al bot', () async {
      await startServer(quickBot());
      final (c, _) = await TestClient.login(server.port);
      c.send({'type': Protocol.quickMatch});
      c.send({'type': Protocol.cancelQueue});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(c.received.any((m) => m['type'] == Protocol.matchStarted), false);
    });

    test('irse de una partida contra el bot la pierde', () async {
      await startServer(quickBot());
      final (c, _) = await TestClient.login(server.port);
      c.send({'type': Protocol.quickMatch});
      await c.next(Protocol.matchStarted);
      c.send({'type': Protocol.leaveMatch});
      final end = await c.next(Protocol.matchEnded);
      expect(end['reason'], Protocol.endedByLeaving);
      expect(end['winner'], 'b');
      expect(end['coins'], 0);
    });
  });

  test('al apagarse avisa que la partida se anuló', () async {
    await startServer();
    final (a, b) = await pair();
    await server.stop();
    for (final c in [a, b]) {
      final end = await c.next(Protocol.matchEnded);
      expect(end['reason'], Protocol.endedByCancellation);
      expect(end['winner'], isNull);
    }
  });

  test('responde /health y nada más por HTTP', () async {
    await startServer();
    final http = HttpClient();
    addTearDown(http.close);
    Future<int> status(String path) async {
      final r = await (await http
              .getUrl(Uri.parse('http://127.0.0.1:${server.port}$path')))
          .close();
      await r.drain<void>();
      return r.statusCode;
    }

    expect(await status('/health'), 200);
    expect(await status('/ws'), 404);
    expect(await status('/'), 404);
  });
}
