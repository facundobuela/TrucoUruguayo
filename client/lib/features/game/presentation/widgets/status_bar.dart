import 'package:flutter/material.dart';

/// Barra con el último hecho relevante de la partida.
class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.message,
    required this.isThinking,
    this.opponentLabel = 'El Bot',
    this.secondsLeft,
  });

  final String message;

  /// Si es `true` muestra "El Bot está pensando..." en lugar del mensaje.
  final bool isThinking;
  final String opponentLabel;

  /// Segundos que quedan del turno, si tiene límite.
  final int? secondsLeft;

  @override
  Widget build(BuildContext context) {
    final text = isThinking ? '$opponentLabel está pensando...' : message;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
      color: Colors.black26,
      child: Text(
        secondsLeft == null ? text : '$text · $secondsLeft s',
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.bold,
          color: Colors.amberAccent,
        ),
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
