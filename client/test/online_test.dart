import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:truco_client/features/online/online_account_store.dart';
import 'package:truco_client/features/online/online_client.dart';
import 'package:truco_client/features/online/online_game_controller.dart';
import 'package:truco_core/truco_core.dart';
import 'package:truco_server/truco_server.dart';

import 'helpers/memory_account_store.dart';

/// El cliente contra el servidor de verdad, por WebSocket.
void main() {
  late GameServer server;

  Future<void> startServer({
    Duration botFallbackDelay = const Duration(seconds: 20),
    Duration reconnectWindow = const Duration(seconds: 45),
    int port = 0,
    Store? store,
    TrucoMatch Function()? matchFactory,
  }) async {
    server = GameServer(
      config: ServerConfig(
        port: port,
        maxMessagesPerSecond: 100000,
        botThinkTime: Duration.zero,
        botFallbackDelay: botFallbackDelay,
        reconnectWindow: reconnectWindow,
      ),
      store: store ?? MemoryStore(),
      log: (_) {},
      matchFactory: matchFactory,
    );
    await server.start();
  }

  tearDown(() => server.stop());

  OnlineClient newClient([OnlineAccountStore? accounts]) {
    final c = OnlineClient(
      server: Uri.parse('ws://127.0.0.1:${server.port}/ws'),
      accounts: accounts ?? MemoryAccountStore(),
      retryDelay: const Duration(milliseconds: 20),
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<OnlineClient> login([OnlineAccountStore? accounts]) async {
    final c = newClient(accounts);
    unawaited(c.connect());
    await until(() => c.status == OnlineStatus.ready);
    return c;
  }

  Future<(OnlineClient, OnlineClient)> pair() async {
    final a = await login(MemoryAccountStore(name: 'Ana'));
    final b = await login(MemoryAccountStore(name: 'Bea'));
    a.quickMatch();
    await until(() => a.waiting == OnlineWait.opponent);
    b.quickMatch();
    await until(() => a.game?.view != null && b.game?.view != null);
    return (a, b);
  }

  test('crea la cuenta una vez y la recuerda', () async {
    await startServer();
    final accounts = MemoryAccountStore();
    final first = await login(accounts);
    expect(first.name, startsWith('Invitado'));
    expect(first.humanReward, 2);
    expect(first.botReward, 1);
    final token = accounts.token;
    expect(token, isNotNull);
    final again = await login(accounts);
    expect(accounts.token, token);
    expect(again.name, first.name);
  });

  test('si el servidor no conoce la cuenta empieza otra', () async {
    await startServer();
    final accounts = MemoryAccountStore(token: 'viejo', name: 'Facu');
    final c = await login(accounts);
    expect(c.name, 'Facu');
    expect(accounts.token, isNot('viejo'));
  });

  test('una partida entera: los dos coinciden y cobra el ganador', () async {
    // Los dos con flor: se define en una mano con Contraflor al Resto.
    await startServer(
      matchFactory: () => TrucoMatch(seedSupplier: _seedWithTwoFlores),
    );
    final (a, b) = await pair();
    expect(a.game!.opponentName, 'Bea');
    expect(b.game!.opponentLabel, 'Ana');
    final bots = [AutoPlayer(a.game!), AutoPlayer(b.game!)];
    await until(
      () =>
          a.game!.matchResultDetail != null ||
          b.game!.matchResultDetail != null,
      timeout: const Duration(seconds: 20),
    );
    await until(() => a.game!.isMatchOver && b.game!.isMatchOver);
    for (final p in bots) {
      p.stop();
    }
    final winner = a.game!.matchWinner!;
    expect(b.game!.matchWinner, winner);
    final aWon = winner == a.game!.view!.me;
    expect(a.coins, aWon ? 2 : 0);
    expect(b.coins, aWon ? 0 : 2);
    expect((aWon ? a : b).game!.matchResultDetail, 'Ganaste 2 monedas.');
  });

  test('sin rivales aparece el Bot', () async {
    await startServer(botFallbackDelay: const Duration(milliseconds: 50));
    final c = await login();
    c.quickMatch();
    await until(() => c.game?.view != null);
    expect(c.game!.opponentIsBot, true);
    expect(c.game!.opponentLabel, 'El Bot');
    expect(c.game!.reward, 1);
  });

  test('sala con código', () async {
    await startServer();
    final a = await login(), b = await login();
    a.createRoom();
    await until(() => a.roomCode != null);
    b.joinRoom('XXXXX');
    String? error;
    await until(() => (error ??= b.takeError()) != null);
    expect(error, contains('código'));
    b.joinRoom(a.roomCode!);
    await until(() => a.game != null && b.game != null);
    expect(a.game!.reward, 0);
    expect(a.roomCode, isNull);
  });

  test('si el rival abandona se avisa y se cobra', () async {
    await startServer();
    final (a, b) = await pair();
    a.game!.leaveMatch();
    await until(() => b.game!.isMatchOver);
    expect(b.game!.matchWinner, b.game!.view!.me);
    expect(b.game!.matchResultDetail, 'Ana abandonó.\nGanaste 2 monedas.');
    expect(b.coins, 2);
  });

  test('tras un corte sigue en la misma mesa', () async {
    await startServer();
    final accounts = MemoryAccountStore(name: 'Ana');
    final a = await login(accounts);
    final b = await login(MemoryAccountStore(name: 'Bea'));
    a.quickMatch();
    b.quickMatch();
    await until(() => a.game?.view != null && b.game?.view != null);
    final game = a.game!;
    final cards = game.view!.myCards;
    unawaited(a.connect()); // corta y vuelve a entrar
    await until(() => a.status != OnlineStatus.ready);
    await until(() => a.status == OnlineStatus.ready);
    await pumpEventQueue();
    expect(a.game, same(game));
    expect(game.view!.myCards, cards);
    expect(game.statusMessage, isNot(contains('conexión')));
  });

  test('si el servidor se reinicia, se anula y se vuelve a conectar', () async {
    final store = MemoryStore();
    await startServer(store: store);
    final port = server.port;
    final (a, _) = await pair();
    await server.stop();
    await until(() => a.game!.isMatchOver);
    expect(a.game!.matchWinner, isNull);
    expect(a.game!.matchResultDetail, 'El servidor se reinició.');
    await until(() => a.status == OnlineStatus.disconnected);
    await startServer(port: port, store: store);
    await until(() => a.status == OnlineStatus.ready);
    expect(a.name, 'Ana');
  });

  test('si la partida terminó durante el corte, lo dice', () async {
    await startServer(reconnectWindow: const Duration(milliseconds: 30));
    final (a, b) = await pair();
    final other = a.accounts as MemoryAccountStore;
    // Otra conexión de la misma cuenta desplaza a la primera y abandona.
    final second = await login(other);
    await until(() => a.status == OnlineStatus.replaced);
    expect(a.game!.statusMessage, contains('otro dispositivo'));
    expect(a.game!.isPlayerTurn, false);
    await until(() => second.game?.view != null);
    second.game!.leaveMatch();
    await until(() => b.game!.isMatchOver);
    unawaited(a.connect());
    await until(() => a.game!.isMatchOver);
    expect(a.game!.matchResultDetail, contains('no tenías conexión'));
  });

  group('parseServer', () {
    Uri? parse(String raw, {bool tls = true}) =>
        OnlineClient.parseServer(raw, requireTls: tls);

    test('agrega la ruta y exige cifrado al publicar', () {
      expect(parse('wss://truco.example'), Uri.parse('wss://truco.example/ws'));
      expect(parse('ws://10.0.2.2:8080'), isNull);
      expect(
        parse('ws://10.0.2.2:8080', tls: false),
        Uri.parse('ws://10.0.2.2:8080/ws'),
      );
    });

    test('sin servidor o con una dirección inválida no hay modo online', () {
      for (final raw in ['', 'truco', 'https://truco.example', 'wss://']) {
        expect(parse(raw, tls: false), isNull, reason: raw);
      }
    });
  });
}

Future<void> until(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) throw TimeoutException('until');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

List<int> _seedWithTwoFlores() {
  while (true) {
    final seed = Deck.generateSeed();
    final d = Deck.deal(seed);
    if (FlorCalculator.evaluate(d.cardsA, d.sample).hasFlor &&
        FlorCalculator.evaluate(d.cardsB, d.sample).hasFlor) {
      return seed;
    }
  }
}

/// Juega sola a través del controlador, como lo haría la pantalla, y apuesta
/// todo a la flor.
class AutoPlayer {
  AutoPlayer(this.game) {
    _timer = Timer.periodic(const Duration(milliseconds: 5), (_) => _step());
  }

  final OnlineGameController game;
  late final Timer _timer;

  static const _preferred = <GameAction>[
    CallAction(BetCall.contraflorAlResto),
    RespondAction(BetResponse.quiero),
    CallAction(BetCall.flor),
  ];

  void stop() => _timer.cancel();

  void _step() {
    if (!game.isPlayerTurn) return;
    final action = _preferred.firstWhere(game.view!.legalActions.contains);
    final error = game.perform(action);
    if (error != null) throw StateError(error);
  }
}
