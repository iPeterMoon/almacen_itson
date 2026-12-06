import 'package:flutter/material.dart';
import 'package:signature/signature.dart';

import '../tema/tema.dart';

/// Bloque de firma del Figma: etiqueta ("Entregado por:"), nombre de quien firma,
/// área para firmar y "Limpiar firma". Lo usan la boleta (HU6/HU8) y la devolución
/// de préstamos (HU9). La firma se obtiene del [controlador] con `toPngBytes()`.
class BloqueFirma extends StatelessWidget {
  const BloqueFirma({
    super.key,
    required this.etiqueta,
    required this.nombre,
    required this.controlador,
    required this.alLimpiar,
    this.aviso,
    this.error,
  });

  final String etiqueta;
  final String nombre;
  final SignatureController controlador;
  final VoidCallback alLimpiar;

  /// Se muestra antes del área de firma.
  final Widget? aviso;

  /// Mensaje en rojo debajo del área de firma (por ejemplo, si falta firmar).
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: error == null ? Colores.borde : Colores.peligro,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etiqueta,
            style: const TextStyle(color: Colores.textoSuave, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            nombre,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          if (aviso != null) ...[const SizedBox(height: 12), aviso!],
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Semantics(
              label: 'Área de firma de $nombre',
              child: Signature(
                controller: controlador,
                height: 150,
                backgroundColor: Colores.filaAlterna,
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: error == null
                    ? const SizedBox.shrink()
                    : Text(
                        error!,
                        style: const TextStyle(
                          color: Colores.peligro,
                          fontSize: 12.5,
                        ),
                      ),
              ),
              TextButton.icon(
                onPressed: () {
                  controlador.clear();
                  alLimpiar();
                },
                icon: const Icon(Icons.refresh),
                label: const Text('Limpiar firma'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
