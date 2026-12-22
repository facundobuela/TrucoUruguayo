import 'dart:io';

import 'package:test/test.dart';
import 'package:truco_server/truco_server.dart';

/// Las mismas pruebas para los dos almacenamientos. PostgreSQL sólo se prueba
/// si `TEST_DATABASE_URL` apunta a una base (en la CI o en la máquina local).
void main() {
  _storeTests('MemoryStore', () async => MemoryStore());

  final url = Platform.environment['TEST_DATABASE_URL'];
  _storeTests('PostgresStore', () => PostgresStore.connect(url!),
      skip: url == null ? 'Falta TEST_DATABASE_URL' : null);
}

void _storeTests(String name, Future<Store> Function() open, {String? skip}) {
  group(name, () {
    late Store store;
    setUpAll(() async => store = await open());
    tearDownAll(() => store.close());

    Future<String> player() async =>
        (await store.createGuest('Ana')).account.id;

    /// El saldo siempre es la suma de los movimientos.
    Future<void> expectCoins(String id, int coins) async {
      expect(await store.coinsOf(id), coins);
      final ledger = await store.ledgerOf(id);
      expect(ledger.fold(0, (sum, e) => sum + e.delta), coins);
      if (ledger.isNotEmpty) expect(ledger.last.balance, coins);
    }

    test('la cuenta se encuentra sólo con su token', () async {
      final created = await store.createGuest('Ana');
      final found = await store.findByToken(created.token);
      expect(found!.id, created.account.id);
      expect(found.coins, 0);
      expect(await store.findByToken('otro'), isNull);
      await store.rename(found.id, 'Bea');
      expect((await store.findByToken(created.token))!.name, 'Bea');
    });

    test('ganar suma el premio y perder no resta', () async {
      final a = await player(), b = await player();
      final m = await store.openMatch(playerA: a, playerB: b, reward: 2);
      await expectCoins(b, 0);
      expect(await store.settleMatch(m, winnerId: b), 2);
      final again = await store.openMatch(playerA: a, playerB: b, reward: 2);
      await store.settleMatch(again, winnerId: b);
      await expectCoins(a, 0);
      await expectCoins(b, 4);
    });

    test('cobrar dos veces paga una sola, y al otro no le paga', () async {
      final a = await player(), b = await player();
      final m = await store.openMatch(playerA: a, playerB: b, reward: 2);
      expect(
        await Future.wait([
          store.settleMatch(m, winnerId: a),
          store.settleMatch(m, winnerId: a),
        ]),
        [2, 2],
      );
      expect(await store.settleMatch(m, winnerId: b), 0);
      await expectCoins(a, 2);
      await expectCoins(b, 0);
    });

    test('sólo cobra alguien que jugó', () async {
      final a = await player(), b = await player(), c = await player();
      final m = await store.openMatch(playerA: a, playerB: b, reward: 2);
      await expectLater(
          store.settleMatch(m, winnerId: c), throwsA(isA<ArgumentError>()));
      await expectLater(
          store.settleMatch(m, winnerId: null), throwsA(isA<ArgumentError>()));
      await expectCoins(c, 0);
    });

    test('contra el bot: cobra si gana, y cuenta para el tope', () async {
      final a = await player();
      Future<int> play({required String? winner, int reward = 1}) async =>
          store.settleMatch(await store.openMatch(playerA: a, reward: reward),
              winnerId: winner);
      expect(await play(winner: a), 1);
      expect(await play(winner: null), 0);
      expect(await play(winner: a, reward: 0), 0);
      await expectCoins(a, 1);
      Future<int> count(Duration ago) =>
          store.botRewardsOf(a, since: DateTime.now().subtract(ago));
      expect(await count(const Duration(hours: 24)), 1);
      expect(await count(const Duration(hours: -1)), 0);
    });

    test('una partida anulada ya no paga', () async {
      final a = await player(), b = await player();
      final m = await store.openMatch(playerA: a, playerB: b, reward: 2);
      expect(await store.cancelOpenMatches(), greaterThanOrEqualTo(1));
      expect(await store.settleMatch(m, winnerId: a), 0);
      expect(await store.cancelOpenMatches(), 0);
      await expectCoins(a, 0);
    });

    test('cuenta los cruces de una pareja en cualquier orden', () async {
      final a = await player(), b = await player();
      await store.openMatch(playerA: a, playerB: b, reward: 2);
      await store.openMatch(playerA: b, playerB: a, reward: 2);
      await store.openMatch(playerA: a, playerB: b, reward: 0, quick: false);
      Future<int> count(Duration ago) =>
          store.matchesBetween(a, b, since: DateTime.now().subtract(ago));
      expect(await count(const Duration(hours: 24)), 2);
      expect(await count(const Duration(hours: -1)), 0);
    });
  });
}
