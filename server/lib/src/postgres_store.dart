import 'package:postgres/postgres.dart';

import 'store.dart';

const List<String> _schema = [
  '''
  CREATE TABLE IF NOT EXISTS accounts (
    id          text PRIMARY KEY,
    name        text NOT NULL,
    token_hash  text NOT NULL UNIQUE,
    coins       bigint NOT NULL DEFAULT 0 CHECK (coins >= 0),
    created_at  timestamptz NOT NULL DEFAULT now()
  )''',
  '''
  CREATE TABLE IF NOT EXISTS matches (
    id          text PRIMARY KEY,
    player_a    text NOT NULL REFERENCES accounts (id),
    player_b    text REFERENCES accounts (id), -- NULL: el bot
    reward      integer NOT NULL CHECK (reward >= 0),
    quick       boolean NOT NULL,
    status      text NOT NULL DEFAULT 'open'
                CHECK (status IN ('open', 'settled', 'cancelled')),
    winner      text REFERENCES accounts (id), -- NULL si ganó el bot
    created_at  timestamptz NOT NULL DEFAULT now(),
    ended_at    timestamptz,
    CHECK (player_a <> player_b)
  )''',
  '''
  CREATE INDEX IF NOT EXISTS matches_open ON matches (id) WHERE status = 'open'
  ''',
  '''
  CREATE INDEX IF NOT EXISTS matches_players
    ON matches (player_a, player_b, created_at)''',
  '''
  CREATE TABLE IF NOT EXISTS ledger (
    id             bigserial PRIMARY KEY,
    account_id     text NOT NULL REFERENCES accounts (id),
    delta          bigint NOT NULL CHECK (delta <> 0),
    balance_after  bigint NOT NULL,
    reason         text NOT NULL,
    match_id       text REFERENCES matches (id),
    created_at     timestamptz NOT NULL DEFAULT now()
  )''',
  'CREATE INDEX IF NOT EXISTS ledger_account ON ledger (account_id, id)',
];

/// Datos en PostgreSQL.
class PostgresStore implements Store {
  PostgresStore._(this._pool);

  final Pool<void> _pool;

  /// Se conecta a [url] (`postgresql://usuario:clave@host/base?sslmode=...`) y
  /// crea las tablas que falten. Salvo `sslmode=disable`, exige TLS con
  /// certificado válido.
  static Future<PostgresStore> connect(String url) async {
    final uri = Uri.parse(url);
    final user = uri.userInfo.split(':');
    final pool = Pool<void>.withEndpoints(
      [
        Endpoint(
          host: uri.host,
          port: uri.hasPort ? uri.port : 5432,
          database:
              uri.pathSegments.isEmpty ? 'postgres' : uri.pathSegments.first,
          username: user[0].isEmpty ? null : Uri.decodeComponent(user[0]),
          password: user.length < 2
              ? null
              : Uri.decodeComponent(user.sublist(1).join(':')),
        ),
      ],
      settings: PoolSettings(
        maxConnectionCount: 5,
        // El plan gratuito de Neon apaga la base cuando no se usa y corta las
        // conexiones: hay que comprobarlas antes de reutilizarlas.
        idleCheckAfter: const Duration(seconds: 30),
        connectTimeout: const Duration(seconds: 15),
        queryTimeout: const Duration(seconds: 15),
        sslMode: uri.queryParameters['sslmode'] == 'disable'
            ? SslMode.disable
            : SslMode.verifyFull,
      ),
    );
    for (final statement in _schema) {
      await pool.execute(statement);
    }
    return PostgresStore._(pool);
  }

  static Future<Result> _run(Session s, String sql, List<Object?> args) =>
      s.execute(sql, parameters: args);

  @override
  Future<({Account account, String token})> createGuest(String name) async {
    final id = randomId();
    final token = randomId(32);
    await _run(
      _pool,
      r'INSERT INTO accounts (id, name, token_hash) VALUES ($1, $2, $3)',
      [id, name, hashToken(token)],
    );
    return (account: Account(id: id, name: name, coins: 0), token: token);
  }

  @override
  Future<Account?> findByToken(String token) async {
    final rows = await _run(
      _pool,
      r'SELECT id, name, coins FROM accounts WHERE token_hash = $1',
      [hashToken(token)],
    );
    if (rows.isEmpty) return null;
    final [id, name, coins] = rows.first.toList();
    return Account(id: id as String, name: name as String, coins: coins as int);
  }

  @override
  Future<void> rename(String accountId, String name) => _run(
      _pool, r'UPDATE accounts SET name = $2 WHERE id = $1', [accountId, name]);

  @override
  Future<int> coinsOf(String accountId) async {
    final rows = await _run(
        _pool, r'SELECT coins FROM accounts WHERE id = $1', [accountId]);
    return rows.first[0] as int;
  }

  @override
  Future<String> openMatch({
    required String playerA,
    String? playerB,
    required int reward,
    bool quick = true,
  }) async {
    final id = randomId();
    await _run(
      _pool,
      'INSERT INTO matches (id, player_a, player_b, reward, quick) '
      r'VALUES ($1, $2, $3, $4, $5)',
      [id, playerA, playerB, reward, quick],
    );
    return id;
  }

  @override
  Future<int> settleMatch(String matchId, {required String? winnerId}) =>
      _pool.runTx((tx) async {
        final rows = await _run(
          tx,
          'SELECT status, winner, reward, player_a, player_b FROM matches '
          r'WHERE id = $1 FOR UPDATE',
          [matchId],
        );
        final m = rows.first.toColumnMap();
        if (winnerId != m['player_a'] && winnerId != m['player_b']) {
          throw ArgumentError('El ganador no jugó la partida');
        }
        final earned = winnerId == null ? 0 : m['reward'] as int;
        if (m['status'] == 'settled' && m['winner'] == winnerId) return earned;
        if (m['status'] != 'open') return 0;
        await _run(
          tx,
          r"UPDATE matches SET status = 'settled', winner = $2, "
          r'ended_at = now() WHERE id = $1',
          [matchId, winnerId],
        );
        if (earned > 0) await _move(tx, winnerId!, earned, 'win', matchId);
        return earned;
      });

  /// Mueve monedas y lo anota en el historial, dentro de una transacción.
  static Future<void> _move(Session tx, String accountId, int delta,
      String reason, String? matchId) async {
    final row = await _run(
      tx,
      r'UPDATE accounts SET coins = coins + $2 WHERE id = $1 RETURNING coins',
      [accountId, delta],
    );
    await _run(
      tx,
      'INSERT INTO ledger (account_id, delta, balance_after, reason, match_id) '
      r'VALUES ($1, $2, $3, $4, $5)',
      [accountId, delta, row.first[0], reason, matchId],
    );
  }

  @override
  Future<int> cancelOpenMatches() async {
    final result = await _pool
        .execute("UPDATE matches SET status = 'cancelled', ended_at = now() "
            "WHERE status = 'open'");
    return result.affectedRows;
  }

  @override
  Future<int> matchesBetween(String accountA, String accountB,
      {required DateTime since}) async {
    final rows = await _run(
      _pool,
      r'SELECT count(*) FROM matches WHERE quick AND created_at > $3 '
      r'AND ((player_a = $1 AND player_b = $2) '
      r'OR (player_a = $2 AND player_b = $1))',
      [accountA, accountB, since.toUtc()],
    );
    return rows.first[0] as int;
  }

  @override
  Future<int> botRewardsOf(String accountId, {required DateTime since}) async {
    final rows = await _run(
      _pool,
      r'SELECT count(*) FROM matches WHERE winner = $1 AND player_a = $1 '
      r'AND player_b IS NULL AND reward > 0 AND created_at > $2',
      [accountId, since.toUtc()],
    );
    return rows.first[0] as int;
  }

  @override
  Future<List<({int delta, int balance, String reason})>> ledgerOf(
      String accountId) async {
    final rows = await _run(
      _pool,
      'SELECT delta, balance_after, reason FROM ledger '
      r'WHERE account_id = $1 ORDER BY id',
      [accountId],
    );
    return [
      for (final r in rows)
        (delta: r[0] as int, balance: r[1] as int, reason: r[2] as String)
    ];
  }

  @override
  Future<void> close() => _pool.close();
}
