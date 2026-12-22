import 'package:flutter/material.dart';

/// Pantalla de "Reglas del Truco Uruguayo".
///
/// Presenta los apartados esenciales con explicaciones concisas y visuales:
/// 1. Táctica y objetivo
/// 2. Cartas (Muestra, piezas, sustituto y matas)
/// 3. Valor del Envido
/// 4. Valor de la Flor
class RulesScreen extends StatelessWidget {
  const RulesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1B3B2B),
      appBar: AppBar(
        title: const Text(
          'Reglas',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: const Color(0xFF0F241A),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _RulesHeader(),
                  const SizedBox(height: 14),
                  _buildTacticsSection(context),
                  const SizedBox(height: 12),
                  _buildCardsSection(context),
                  const SizedBox(height: 12),
                  _buildEnvidoSection(context),
                  const SizedBox(height: 12),
                  _buildFlorSection(context),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionCard({
    required BuildContext context,
    required String title,
    required IconData icon,
    required List<Widget> children,
    bool initiallyExpanded = true,
  }) {
    return Material(
      color: const Color(0xFF142E21),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.white24),
      ),
      elevation: 2,
      child: Theme(
        data: Theme.of(context).copyWith(
          dividerColor: Colors.transparent,
        ),
        child: ExpansionTile(
          initiallyExpanded: initiallyExpanded,
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          leading: Icon(icon, color: Colors.amber, size: 24),
          title: Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          iconColor: Colors.amber,
          collapsedIconColor: Colors.white70,
          children: children,
        ),
      ),
    );
  }

  Widget _buildTacticsSection(BuildContext context) {
    return _buildSectionCard(
      context: context,
      title: 'Táctica y objetivo',
      icon: Icons.flag_outlined,
      children: const [
        _RuleItem(
          title: 'Objetivo',
          description:
              'Ganar la partida sumando 30 puntos. Se divide en dos etapas: los primeros 15 son "las malas" y del 16 al 30 son "las buenas".',
        ),
        _RuleItem(
          title: 'Dinámica de la mano',
          description:
              'Cada jugador recibe 3 cartas y se descubre la Muestra. Se disputan hasta 3 rondas tirando una carta por turno.',
        ),
        _RuleItem(
          title: 'Ganar la mano',
          description:
              'Gana quien se lleve 2 de las 3 rondas. Si la primera es parda (empate), define la siguiente. Si la parda es en la segunda o la tercera, gana quien se llevó la primera. Si empatan las tres, gana quien sea mano.',
        ),
        _RuleItem(
          title: 'Cantos de truco',
          description:
              'Suben los puntos de la mano: Truco (2 pts), Retruco (3 pts) y Vale Cuatro (4 pts). Quien no quiere concede los puntos acumulados.',
        ),
        _RuleItem(
          title: 'Táctica y engaño',
          description:
              'El engaño y la picardía son fundamentales. Cantar con poco tanto puede forzar el "No quiero" del rival. Si las cartas no alcanzan, irse al mazo a tiempo evita pérdidas mayores.',
        ),
      ],
    );
  }

  Widget _buildCardsSection(BuildContext context) {
    return _buildSectionCard(
      context: context,
      title: 'Cartas',
      icon: Icons.style_outlined,
      children: const [
        _RuleItem(
          title: 'La Muestra',
          description:
              'Carta descubierta al inicio que fija el palo regente y consagra a las cinco cartas de mayor jerarquía del juego: las Piezas.',
        ),
        SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _PieceBadge(name: '2', role: 'Mayor (30 pts)'),
            _PieceBadge(name: '4', role: '2ª (29 pts)'),
            _PieceBadge(name: '5', role: '3ª (28 pts)'),
            _PieceBadge(name: '11', role: 'Perico (27 pts)'),
            _PieceBadge(name: '10', role: 'Perica (27 pts)'),
          ],
        ),
        SizedBox(height: 8),
        _HighlightBox(
          text:
              'Carta Sustituta: Si la muestra descubierta es una pieza (2, 4, 5, 11 o 10), el 12 (Rey) del palo de la muestra asume exactamente su rol, jerarquía y puntaje.',
        ),
        SizedBox(height: 6),
        _RuleItem(
          title: 'Matas comunes',
          description:
              'Cartas altas fuera de la muestra: 1 de Espada (Macho o Espadilla) > 1 de Basto (Hembra o Bastillo) > 7 de Espada > 7 de Oro.',
        ),
        _RuleItem(
          title: 'Cartas restantes',
          description:
              '3 > 2 > 1 (Copa/Oro) > 12 > 11 > 10 > 7 (Copa/Basto) > 6 > 5 > 4.',
        ),
        _HighlightBox(
          text:
              'Las Negras: Se llama así a los 10 (Sotas), 11 (Caballos) y 12 (Reyes) que NO son del palo de la muestra. Para el Envido y la Flor no suman puntos (valen 0). El 12 de la muestra tampoco suma, salvo que ocupe el lugar de una pieza.',
        ),
      ],
    );
  }

  Widget _buildEnvidoSection(BuildContext context) {
    return _buildSectionCard(
      context: context,
      title: 'Valor del Envido',
      icon: Icons.calculate_outlined,
      children: const [
        _RuleItem(
          title: 'Cuándo se canta',
          description:
              'Exclusivamente en primera ronda, antes de tirar la propia carta ("el envido está primero").',
        ),
        _RuleItem(
          title: 'Con Pieza de la muestra',
          description:
              'La pieza suma su valor base (2=30, 4=29, 5=28, 11/10=27) más la carta común más alta (1 al 7; las negras valen 0). Máximo posible: 37 puntos (2 de la muestra + un 7).',
        ),
        _RuleItem(
          title: 'Sin Piezas',
          description:
              'Dos cartas del mismo palo suman sus valores faciales + 20 (las negras valen 0). Sin dos cartas del mismo palo, cuenta la carta más alta sola. Máximo posible: 33 puntos (7 y 6 del mismo palo).',
        ),
        _RuleItem(
          title: 'Apuestas de Envido',
          description:
              'Envido (2 pts, se puede cantar dos veces), Real Envido (3 pts) y Falta Envido (los puntos que le faltan al puntero para salir de malas [a 15] o para ganar el partido [a 30]). Si no se quiere el primer canto vale 1 punto; si ya se había subido, vale lo acumulado antes del último canto.',
        ),
        _HighlightBox(
          text:
              'En caso de empate en los puntos de Envido, siempre gana el jugador que es Mano.',
        ),
      ],
    );
  }

  Widget _buildFlorSection(BuildContext context) {
    return _buildSectionCard(
      context: context,
      title: 'Valor de la Flor',
      icon: Icons.local_florist_outlined,
      children: const [
        _HighlightBox(
          text:
              'Precedencia absoluta: La Flor anula automáticamente cualquier canto de Envido previo (queda sin valor de puntos).',
        ),
        SizedBox(height: 6),
        _RuleItem(
          title: 'Combinaciones válidas',
          description:
              '1) 3 cartas del mismo palo (sin piezas).\n'
              '2) 1 pieza de la muestra + 2 del mismo palo entre sí.\n'
              '3) 2 piezas de la muestra + cualquier carta.\n'
              '4) 3 piezas de la muestra.',
        ),
        _RuleItem(
          title: 'Cálculo del tanto',
          description:
              'Sin piezas: suma de las 3 cartas + 20 (máx. 38 pts: 7 + 6 + 5 + 20).\n'
              'Con piezas: se toma el valor entero de la pieza más alta (30, 29, 28 o 27) y se le suman las unidades de las demás piezas (el 4 aporta 9, el 5 aporta 8, el 11/10 aportan 7) más el valor de las cartas comunes que acompañen (las negras valen 0).\n'
              'Máximo absoluto de Flor: 47 puntos (2, 4 y 5 de la muestra: 30 + 9 + 8 = 47).',
        ),
        _RuleItem(
          title: 'Cantos de Flor',
          description:
              '• Flor: 3 puntos directos si el rival no tiene flor. Si también tiene y sólo responde "Flor", cada uno se lleva 3.\n'
              '• Con Flor Envido: lo canta quien también tiene flor. Si se quiere, la flor mayor se lleva 5 puntos y la otra no suma. Se puede subir a Contraflor al Resto.\n'
              '• Contraflor al Resto: si se quiere ("Con flor quiero"), define el partido: la flor mayor se lleva los puntos que le faltan para terminar.\n'
              '• Con Flor me achico: no querer la apuesta. Quien la cantó se lleva 3 puntos.\n'
              'Si las flores empatan, gana quien es mano.',
        ),
      ],
    );
  }
}

class _RulesHeader extends StatelessWidget {
  const _RulesHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white12),
      ),
      child: const Row(
        children: [
          Icon(Icons.menu_book_rounded, color: Colors.amber, size: 22),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Reglamento oficial del Truco Uruguayo. Tocá cada apartado para ver u ocultar sus detalles.',
              style: TextStyle(
                fontSize: 13,
                color: Colors.white70,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RuleItem extends StatelessWidget {
  const _RuleItem({
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 6, right: 8),
            width: 5,
            height: 5,
            decoration: const BoxDecoration(
              color: Colors.amber,
              shape: BoxShape.circle,
            ),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.white70,
                  height: 1.4,
                ),
                children: [
                  TextSpan(
                    text: '$title: ',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  TextSpan(text: description),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PieceBadge extends StatelessWidget {
  const _PieceBadge({required this.name, required this.role});

  final String name;
  final String role;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0F241A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: name,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: Colors.amber,
              ),
            ),
            const TextSpan(text: ' '),
            TextSpan(
              text: role,
              style: const TextStyle(
                fontSize: 11,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightBox extends StatelessWidget {
  const _HighlightBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, size: 16, color: Colors.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                color: Colors.white,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
