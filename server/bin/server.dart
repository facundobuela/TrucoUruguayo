import 'dart:async';
import 'dart:io';

import 'package:truco_server/truco_server.dart';

Future<void> main() async {
  final config = ServerConfig.fromEnvironment(Platform.environment);
  final url = config.databaseUrl;
  if (url == null) {
    stderr.writeln('Sin DATABASE_URL: los datos se pierden al reiniciar.');
  }
  final store = url == null ? MemoryStore() : await PostgresStore.connect(url);
  final server = GameServer(config: config, store: store);
  await server.start();
  stderr.writeln('Servidor escuchando en el puerto ${server.port}');

  final stop = Completer<void>();
  void onSignal(ProcessSignal _) {
    if (!stop.isCompleted) stop.complete();
  }

  ProcessSignal.sigint.watch().listen(onSignal);
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(onSignal);
  await stop.future;
  stderr.writeln('Cerrando: se anulan las partidas en curso');
  await server.stop();
  await store.close();
  exit(0);
}
