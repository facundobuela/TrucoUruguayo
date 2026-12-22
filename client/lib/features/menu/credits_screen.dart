import 'package:flutter/material.dart';

/// Un reconocimiento de la pantalla de créditos.
class _Credit {
  const _Credit(this.title, this.body, this.links);

  final String title;
  final String body;
  final List<String> links;
}

/// Créditos de los audios y licencias de los paquetes de la app.
///
/// El crédito de las voces es obligatorio: las grabaciones de referencia son
/// CC BY-SA 4.0 (ver `assets/audio/README.md`).
class CreditsScreen extends StatelessWidget {
  const CreditsScreen({super.key});

  static const List<_Credit> _credits = [
    _Credit(
      'Voces',
      'Generadas por computadora con Chatterbox, de Resemble AI (licencia MIT), '
          'a partir de grabaciones del "Crowdsourced high-quality Argentinian '
          'Spanish speech data set", de Google. Las grabaciones se recortaron, '
          'se unieron y se usaron como referencia de timbre y acento. '
          'Licencia de las grabaciones: CC BY-SA 4.0.',
      [
        'https://www.openslr.org/61/',
        'https://creativecommons.org/licenses/by-sa/4.0/',
      ],
    ),
    _Credit(
      'Efectos de sonido',
      'Hechos con sonidos de "SFX Kit by Wyzowl" (CC0 1.0).',
      ['https://github.com/wyzowl/sfx-kit'],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B3B2B),
      appBar: AppBar(
        title: const Text(
          'Créditos',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: const Color(0xFF0F241A),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                for (final credit in _credits) ...[
                  Text(
                    credit.title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.amber,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    credit.body,
                    style: const TextStyle(fontSize: 14, height: 1.4),
                  ),
                  for (final link in credit.links)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SelectableText(
                        link,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                ],
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                  ),
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: 'Truco Uruguayo',
                  ),
                  child: const Text('Licencias de software'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
