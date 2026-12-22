import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/presentation/game_screen.dart';
import '../menu/widgets/menu_button.dart';
import 'online_client.dart';

/// Sala de espera online: saldo, búsqueda de rival y salas con código.
class OnlineLobbyScreen extends StatefulWidget {
  const OnlineLobbyScreen({super.key, required this.createClient});

  final OnlineClient Function() createClient;

  @override
  State<OnlineLobbyScreen> createState() => _OnlineLobbyScreenState();
}

class _OnlineLobbyScreenState extends State<OnlineLobbyScreen> {
  late final OnlineClient _client = widget.createClient();
  final _code = TextEditingController();
  bool _gameOpen = false;

  @override
  void initState() {
    super.initState();
    _client
      ..addListener(_onClientChanged)
      ..connect();
  }

  @override
  void dispose() {
    _client.dispose();
    _code.dispose();
    super.dispose();
  }

  void _onClientChanged() {
    if (!mounted) return;
    final error = _client.takeError();
    if (error != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error)));
    }
    if (_client.game != null && !_gameOpen) _openGame();
  }

  Future<void> _openGame() async {
    final game = _client.game!;
    _gameOpen = true;
    _code.clear();
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          title: '1 vs 1 contra ${game.opponentIsBot ? 'el Bot' : 'jugador'}',
          controller: game,
        ),
      ),
    );
    _gameOpen = false;
    if (mounted) _client.closeGame();
  }

  Future<void> _editName() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(initial: _client.name),
    );
    if (name != null && name.isNotEmpty && name != _client.name && mounted) {
      await _client.rename(name);
    }
  }

  static String _coins(int n) => n == 1 ? '1 moneda' : '$n monedas';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B3B2B),
      appBar: AppBar(
        title: const Text(
          'Jugar online',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: const Color(0xFF0F241A),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListenableBuilder(
              listenable: _client,
              builder: (context, _) => ListView(
                padding: const EdgeInsets.all(20),
                children: switch (_client.status) {
                  OnlineStatus.connecting => _message('Conectando...'),
                  OnlineStatus.disconnected => _message(
                    // En un alojamiento gratuito el servidor se apaga sin uso.
                    'No pudimos conectarnos. Si el servidor estaba dormido, '
                    'puede tardar un minuto. Reintentando...',
                    action: ('Reintentar ahora', _client.connect),
                  ),
                  OnlineStatus.replaced => _message(
                    'Tu cuenta se abrió en otro dispositivo.',
                    loading: false,
                    action: ('Jugar en este', _client.connect),
                  ),
                  OnlineStatus.ready => [
                    _AccountCard(
                      name: _client.name,
                      coins: _coins(_client.coins),
                      onEditName: _client.waiting == OnlineWait.none
                          ? _editName
                          : null,
                    ),
                    const SizedBox(height: 24),
                    ...switch (_client.waiting) {
                      OnlineWait.none => _options(),
                      OnlineWait.opponent => _message(
                        'Buscando rival...',
                        detail: 'Si no aparece nadie, jugás contra el Bot.',
                        action: ('Cancelar', _client.cancelWait),
                      ),
                      OnlineWait.friend => _friendRoom(),
                    },
                  ],
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _options() => [
    MenuButton(
      label: 'Buscar rival',
      icon: Icons.search,
      primary: true,
      onPressed: _client.quickMatch,
    ),
    const SizedBox(height: 8),
    _hint(
      'Ganás ${_coins(_client.humanReward)} si le ganás a una persona. '
      'Si no hay nadie, jugás contra el Bot por ${_coins(_client.botReward)}.',
    ),
    const SizedBox(height: 28),
    const Text(
      'Jugar con un amigo',
      style: TextStyle(fontSize: 15, color: Colors.white70),
    ),
    const SizedBox(height: 12),
    MenuButton(
      label: 'Crear sala',
      icon: Icons.add,
      onPressed: _client.createRoom,
    ),
    const SizedBox(height: 12),
    Row(
      children: [
        Expanded(
          child: TextField(
            controller: _code,
            maxLength: 5,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Código de la sala',
              border: OutlineInputBorder(),
              counterText: '',
            ),
            onSubmitted: (_) => _join(),
          ),
        ),
        const SizedBox(width: 12),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.green[700],
            foregroundColor: Colors.white,
            minimumSize: const Size(88, 48),
          ),
          onPressed: _join,
          child: const Text('Entrar'),
        ),
      ],
    ),
    const SizedBox(height: 8),
    _hint('Las partidas con un amigo no dan monedas.'),
  ];

  void _join() {
    final code = _code.text.trim();
    if (code.isNotEmpty) _client.joinRoom(code);
  }

  List<Widget> _friendRoom() => [
    const Text(
      'Pasale este código a tu amigo',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 15, color: Colors.white70),
    ),
    const SizedBox(height: 12),
    SelectableText(
      _client.roomCode ?? '',
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 40,
        fontWeight: FontWeight.bold,
        letterSpacing: 8,
        color: Colors.amber,
      ),
    ),
    Center(
      child: TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: Colors.white70),
        icon: const Icon(Icons.copy, size: 18),
        label: const Text('Copiar'),
        onPressed: () =>
            Clipboard.setData(ClipboardData(text: _client.roomCode ?? '')),
      ),
    ),
    ..._message(
      'Esperando a que entre...',
      action: ('Cancelar', _client.cancelWait),
    ),
  ];

  static Widget _hint(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: const TextStyle(fontSize: 13, color: Colors.white70),
  );

  static List<Widget> _message(
    String text, {
    String? detail,
    bool loading = true,
    (String, VoidCallback)? action,
  }) => [
    const SizedBox(height: 24),
    if (loading)
      const Center(child: CircularProgressIndicator(color: Colors.amber)),
    const SizedBox(height: 16),
    Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 16),
    ),
    if (detail != null) ...[const SizedBox(height: 6), _hint(detail)],
    if (action != null) ...[
      const SizedBox(height: 16),
      Center(
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
          onPressed: action.$2,
          child: Text(action.$1),
        ),
      ),
    ],
  ];
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.name,
    required this.coins,
    required this.onEditName,
  });

  final String name;
  final String coins;
  final VoidCallback? onEditName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFF142E21),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(
                      Icons.monetization_on,
                      size: 18,
                      color: Colors.amber,
                    ),
                    const SizedBox(width: 6),
                    Text(coins, style: const TextStyle(color: Colors.amber)),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Cambiar nombre',
            onPressed: onEditName,
          ),
        ],
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});
  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Tu nombre'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 16,
      decoration: const InputDecoration(helperText: 'Lo ve tu rival'),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      TextButton(onPressed: _save, child: const Text('Guardar')),
    ],
  );
}
