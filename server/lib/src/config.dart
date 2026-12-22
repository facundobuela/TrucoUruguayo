/// Parámetros del servidor. Se leen de variables de entorno (ver README).
class ServerConfig {
  final int port;

  /// Conexión a PostgreSQL; sin ella los datos se guardan sólo en memoria.
  final String? databaseUrl;

  /// Tiempo para jugar o responder antes de la jugada automática.
  final Duration turnTime;

  /// Turnos seguidos sin jugar que hacen perder la partida.
  final int maxMissedTurns;

  /// Cuánto se espera a un jugador que perdió la conexión, por corte...
  final Duration reconnectWindow;

  /// ...y en total durante toda la partida.
  final Duration reconnectBudget;

  /// Espera máxima entre manos si alguno no toca "Siguiente Mano".
  final Duration nextHandDelay;

  /// Cuánto se busca una persona antes de poner un bot.
  final Duration botFallbackDelay;

  /// Lo que tarda el bot en jugar, al menos (se le suma un rato al azar).
  final Duration botThinkTime;

  /// Monedas por ganarle a una persona encontrada por la búsqueda.
  final int humanReward;

  /// Monedas por ganarle al bot.
  final int botReward;

  /// Victorias contra el bot que dan monedas, por jugador y cada 24 horas. Sin
  /// tope, un programa podría juntar monedas jugando solo todo el día.
  final int maxBotRewardsPerDay;

  /// Partidas de la búsqueda que pueden jugar entre sí los mismos dos jugadores
  /// cada 24 horas. Evita que uno se deje ganar para darle monedas al otro.
  final int maxMatchesPerPair;

  /// Cuentas de invitado nuevas por IP y por hora.
  final int maxNewAccountsPerHour;

  /// Encabezado con la IP real que agrega el proxy del alojamiento (en Render,
  /// `CF-Connecting-IP`). Sin proxy debe quedar vacío: un cliente podría mentir.
  final String? clientIpHeader;

  /// Mensajes por segundo que se aceptan de una conexión antes de cortarla.
  final int maxMessagesPerSecond;

  const ServerConfig({
    this.port = 8080,
    this.databaseUrl,
    this.turnTime = const Duration(seconds: 30),
    this.maxMissedTurns = 3,
    this.reconnectWindow = const Duration(seconds: 45),
    this.reconnectBudget = const Duration(seconds: 120),
    this.nextHandDelay = const Duration(seconds: 10),
    this.botFallbackDelay = const Duration(seconds: 20),
    this.botThinkTime = const Duration(milliseconds: 1200),
    this.humanReward = 2,
    this.botReward = 1,
    this.maxBotRewardsPerDay = 10,
    this.maxMatchesPerPair = 5,
    this.maxNewAccountsPerHour = 20,
    this.clientIpHeader,
    this.maxMessagesPerSecond = 20,
  });

  factory ServerConfig.fromEnvironment(Map<String, String> env) {
    const d = ServerConfig();
    String? text(String key) {
      final v = env[key]?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    int number(String key, int fallback, {int min = 0, int? max}) {
      final raw = text(key);
      if (raw == null) return fallback;
      final v = int.tryParse(raw);
      if (v == null || v < min || (max != null && v > max)) {
        throw FormatException('Valor inválido para $key: "$raw"');
      }
      return v;
    }

    Duration seconds(String key, Duration fallback) =>
        Duration(seconds: number(key, fallback.inSeconds, min: 1));

    return ServerConfig(
      port: number('PORT', d.port, max: 65535),
      databaseUrl: text('DATABASE_URL'),
      turnTime: seconds('TURN_SECONDS', d.turnTime),
      reconnectWindow: seconds('RECONNECT_SECONDS', d.reconnectWindow),
      reconnectBudget: seconds('RECONNECT_TOTAL_SECONDS', d.reconnectBudget),
      nextHandDelay: seconds('NEXT_HAND_SECONDS', d.nextHandDelay),
      botFallbackDelay: seconds('BOT_FALLBACK_SECONDS', d.botFallbackDelay),
      humanReward: number('HUMAN_REWARD', d.humanReward),
      botReward: number('BOT_REWARD', d.botReward),
      maxBotRewardsPerDay:
          number('MAX_BOT_REWARDS_PER_DAY', d.maxBotRewardsPerDay),
      maxMatchesPerPair:
          number('MAX_MATCHES_PER_PAIR', d.maxMatchesPerPair, min: 1),
      maxNewAccountsPerHour:
          number('MAX_NEW_ACCOUNTS_PER_HOUR', d.maxNewAccountsPerHour, min: 1),
      clientIpHeader: text('CLIENT_IP_HEADER'),
    );
  }
}
