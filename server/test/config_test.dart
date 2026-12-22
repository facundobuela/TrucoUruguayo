import 'package:test/test.dart';
import 'package:truco_server/truco_server.dart';

void main() {
  test('sin variables usa los valores por defecto', () {
    final c = ServerConfig.fromEnvironment(const {});
    expect(c.humanReward, 2);
    expect(c.botReward, 1);
    expect(c.databaseUrl, isNull);
  });

  test('los premios se configuran', () {
    final c = ServerConfig.fromEnvironment(
        const {'HUMAN_REWARD': '20', 'BOT_REWARD': '0', 'DATABASE_URL': ' '});
    expect(c.humanReward, 20);
    expect(c.botReward, 0);
    expect(c.databaseUrl, isNull);
  });

  test('un valor inválido no arranca en silencio', () {
    for (final env in const [
      {'HUMAN_REWARD': '-1'},
      {'BOT_REWARD': 'uno'},
      {'TURN_SECONDS': '0'},
      {'PORT': '99999'},
    ]) {
      expect(() => ServerConfig.fromEnvironment(env), throwsFormatException,
          reason: '$env');
    }
  });
}
