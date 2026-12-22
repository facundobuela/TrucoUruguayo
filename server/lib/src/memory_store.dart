import 'store.dart';

/// Datos en memoria, para desarrollo y pruebas: se pierden al reiniciar.
class MemoryStore implements Store {
  final Map<String, _Account> _accounts = {};
  final Map<String, String> _idByTokenHash = {};
  final Map<String, _Match> _matches = {};

  _Account _account(String id) =>
      _accounts[id] ?? (throw StateError('Cuenta inexistente'));

  @override
  Future<({Account account, String token})> createGuest(String name) async {
    final id = randomId();
    final token = randomId(32);
    final account = _accounts[id] = _Account(id, name);
    _idByTokenHash[hashToken(token)] = id;
    return (account: account.snapshot(), token: token);
  }

  @override
  Future<Account?> findByToken(String token) async =>
      _accounts[_idByTokenHash[hashToken(token)]]?.snapshot();

  @override
  Future<void> rename(String accountId, String name) async =>
      _account(accountId).name = name;

  @override
  Future<int> coinsOf(String accountId) async => _account(accountId).coins;

  @override
  Future<String> openMatch({
    required String playerA,
    String? playerB,
    required int reward,
    bool quick = true,
  }) async {
    if (playerA == playerB) throw ArgumentError('Hacen falta dos jugadores');
    final id = randomId();
    _matches[id] = _Match(playerA, playerB, reward, quick, DateTime.now());
    return id;
  }

  @override
  Future<int> settleMatch(String matchId, {required String? winnerId}) async {
    final m = _matches[matchId]!;
    if (!m.has(winnerId)) throw ArgumentError('El ganador no jugó la partida');
    final earned = winnerId == null ? 0 : m.reward;
    if (m.status == 'settled' && m.winner == winnerId) return earned;
    if (m.status != 'open') return 0;
    m
      ..status = 'settled'
      ..winner = winnerId;
    if (earned > 0) _account(winnerId!).move(earned, 'win');
    return earned;
  }

  @override
  Future<int> cancelOpenMatches() async {
    final open = _matches.values.where((m) => m.status == 'open').toList();
    for (final m in open) {
      m.status = 'cancelled';
    }
    return open.length;
  }

  @override
  Future<int> matchesBetween(String accountA, String accountB,
          {required DateTime since}) async =>
      _matches.values
          .where((m) =>
              m.quick &&
              m.has(accountA) &&
              m.has(accountB) &&
              m.createdAt.isAfter(since))
          .length;

  @override
  Future<int> botRewardsOf(String accountId, {required DateTime since}) async =>
      _matches.values
          .where((m) =>
              m.playerB == null &&
              m.winner == accountId &&
              m.reward > 0 &&
              m.createdAt.isAfter(since))
          .length;

  @override
  Future<List<({int delta, int balance, String reason})>> ledgerOf(
          String accountId) async =>
      List.unmodifiable(_account(accountId).ledger);

  @override
  Future<void> close() async {}
}

class _Account {
  _Account(this.id, this.name);
  final String id;
  String name;
  int coins = 0;
  final List<({int delta, int balance, String reason})> ledger = [];

  void move(int delta, String reason) {
    coins += delta;
    ledger.add((delta: delta, balance: coins, reason: reason));
  }

  Account snapshot() => Account(id: id, name: name, coins: coins);
}

class _Match {
  _Match(this.playerA, this.playerB, this.reward, this.quick, this.createdAt);
  final String playerA;

  /// `null` si el rival es el bot.
  final String? playerB;
  final int reward;
  final bool quick;
  final DateTime createdAt;
  String status = 'open';
  String? winner;

  bool has(String? id) => id == playerA || id == playerB;
}
