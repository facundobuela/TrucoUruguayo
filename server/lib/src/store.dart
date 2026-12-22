import 'dart:convert';
import 'dart:math';

import 'package:truco_core/truco_core.dart' show Sha256;

class Account {
  final String id;
  final String name;
  final int coins;
  const Account({required this.id, required this.name, required this.coins});
}

/// Cuentas, saldos y partidas.
///
/// Todo movimiento de monedas pasa por acá y queda en un historial: el saldo de
/// una cuenta es siempre la suma de sus movimientos. Cada operación es atómica.
abstract class Store {
  /// Crea una cuenta de invitado. El token se entrega una única vez: sólo se
  /// guarda su hash.
  Future<({Account account, String token})> createGuest(String name);

  Future<Account?> findByToken(String token);
  Future<void> rename(String accountId, String name);
  Future<int> coinsOf(String accountId);

  /// Registra una partida que paga [reward] monedas a quien la gane. Sin
  /// [playerB] el rival es el bot. [quick] indica si salió de la búsqueda de
  /// rival (y no de una sala con código).
  Future<String> openMatch({
    required String playerA,
    String? playerB,
    required int reward,
    bool quick = true,
  });

  /// Cierra la partida y le paga a [winnerId] (`null` si ganó el bot). Devuelve
  /// las monedas que ganó. Repetir el pedido no paga dos veces, y no paga nada
  /// si la partida ya se había cerrado con otro resultado.
  Future<int> settleMatch(String matchId, {required String? winnerId});

  /// Anula las partidas que quedaron abiertas al caerse el servidor.
  Future<int> cancelOpenMatches();

  /// Partidas de la búsqueda jugadas entre dos cuentas desde [since].
  Future<int> matchesBetween(String accountA, String accountB,
      {required DateTime since});

  /// Victorias contra el bot que le dieron monedas a la cuenta desde [since].
  Future<int> botRewardsOf(String accountId, {required DateTime since});

  /// Movimientos de una cuenta, del más viejo al más nuevo.
  Future<List<({int delta, int balance, String reason})>> ledgerOf(
      String accountId);

  Future<void> close();
}

final Random _random = Random.secure();

/// Identificador aleatorio de [bytes] bytes en hexadecimal.
String randomId([int bytes = 16]) => [
      for (var i = 0; i < bytes; i++)
        _random.nextInt(256).toRadixString(16).padLeft(2, '0')
    ].join();

/// El token es aleatorio de 256 bits: alcanza con un hash sin sal.
String hashToken(String token) => Sha256.hex(utf8.encode(token));
