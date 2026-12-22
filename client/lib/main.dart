import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'features/game/audio/audioplayers_game_audio.dart';
import 'features/online/online_account_store.dart';
import 'features/online/online_client.dart';

/// Servidor de partidas online. Se define al compilar:
/// `--dart-define=TRUCO_SERVER=wss://...` (sin eso, el modo no se ofrece).
const _server = String.fromEnvironment('TRUCO_SERVER');

void main() {
  final audio = AudioPlayersGameAudio();
  final server = OnlineClient.parseServer(_server, requireTls: kReleaseMode);
  runApp(
    TrucoApp(
      audio: audio,
      createOnlineClient: server == null
          ? null
          : () => OnlineClient(
              server: server,
              accounts: PreferencesAccountStore(),
              audio: audio,
            ),
    ),
  );
}
