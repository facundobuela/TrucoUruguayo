import 'package:truco_client/features/online/online_account_store.dart';

class MemoryAccountStore implements OnlineAccountStore {
  MemoryAccountStore({this.token, this.name});

  String? token;
  String? name;

  @override
  Future<({String? token, String? name})> load() async =>
      (token: token, name: name);

  @override
  Future<void> saveToken(String? token) async => this.token = token;

  @override
  Future<void> saveName(String name) async => this.name = name;
}
