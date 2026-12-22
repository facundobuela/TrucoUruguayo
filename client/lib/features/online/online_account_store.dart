import 'package:shared_preferences/shared_preferences.dart';

/// Dónde recuerda el dispositivo la cuenta online.
abstract class OnlineAccountStore {
  Future<({String? token, String? name})> load();
  Future<void> saveToken(String? token);
  Future<void> saveName(String name);
}

/// Guarda la cuenta de invitado en las preferencias de la app.
///
/// Antes de vender monedas hay que pasar el token al Keychain / Keystore y
/// permitir vincular la cuenta (RNF-SEG-04, RF-01): si se borra la app, la
/// cuenta de invitado se pierde.
class PreferencesAccountStore implements OnlineAccountStore {
  static const _tokenKey = 'online_token';
  static const _nameKey = 'online_name';

  final _prefs = SharedPreferencesAsync();

  @override
  Future<({String? token, String? name})> load() async => (
    token: await _prefs.getString(_tokenKey),
    name: await _prefs.getString(_nameKey),
  );

  @override
  Future<void> saveToken(String? token) => token == null
      ? _prefs.remove(_tokenKey)
      : _prefs.setString(_tokenKey, token);

  @override
  Future<void> saveName(String name) => _prefs.setString(_nameKey, name);
}
