import 'package:flutter/material.dart';

import '../../../../core/tema/tema.dart';
import '../../datos/prestamo.dart';

/// Indicador de estado (HU10), como en el panel: azul para préstamo a tiempo sin
/// devolver, amarillo para `VENCIDO`, verde para devuelto y rojo para robo/extravío.
/// Además del color lleva un icono, para que el estado no dependa solo del color.
class EtiquetaSeguimiento extends StatelessWidget {
  const EtiquetaSeguimiento({super.key, required this.prestamo});

  final PrestamoResumen prestamo;

  // Colores del panel (HU10): azul=a tiempo sin devolver, amarillo=vencido,
  // verde=devuelto, rojo=robo/extravío.
  static (Color fondo, Color texto, IconData? icono) colores(
    SeguimientoPrestamo s,
  ) => switch (s) {
    SeguimientoPrestamo.vigente => (Colores.infoFondo, Colores.primario, null),
    SeguimientoPrestamo.proximoAVencer => (
      Colores.infoFondo,
      Colores.primario,
      Icons.schedule,
    ),
    SeguimientoPrestamo.vencido => (
      Colores.avisoFondo,
      Colores.avisoTexto,
      Icons.warning_amber_rounded,
    ),
    SeguimientoPrestamo.devuelto => (
      Colores.exitoFondo,
      Colores.exitoOscuro,
      Icons.check_circle_outline,
    ),
    SeguimientoPrestamo.roboExtravio => (
      Colores.peligroFondo,
      Colores.peligro,
      Icons.error_outline,
    ),
    SeguimientoPrestamo.desconocido => (
      Colores.encabezadoTabla,
      Colores.textoEtiqueta,
      null,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (fondo, texto, icono) = colores(prestamo.seguimiento);
    return PildoraEstado(
      texto: textoSeguimiento(prestamo),
      fondo: fondo,
      color: texto,
      icono: icono,
    );
  }
}

/// Píldora "Estado" del historial, corta para no amontonar la tabla. Texto HU10
/// independiente del color. Colores: verde=devuelto, azul=a tiempo sin devolver,
/// amarillo=vencido sin devolver, rojo=robo/extravío.
class EtiquetaCumplimiento extends StatelessWidget {
  const EtiquetaCumplimiento({super.key, required this.prestamo});

  final PrestamoResumen prestamo;

  // verde=devuelto, azul=a tiempo, amarillo=vencido sin devolver, rojo=robo/extravío.
  static (Color fondo, Color texto) colores(Cumplimiento c) => switch (c) {
    Cumplimiento.aTiempo => (Colores.exitoFondo, Colores.exitoOscuro),
    // Devuelto con retraso sigue siendo devuelto: verde (el texto dice "Tardío").
    Cumplimiento.tarde => (Colores.exitoFondo, Colores.exitoOscuro),
    Cumplimiento.enPlazo => (Colores.infoFondo, Colores.primario),
    // Próximo a vencer pero NO vencido: azul; vencido sin devolver: amarillo.
    Cumplimiento.porVencer => (Colores.infoFondo, Colores.primario),
    Cumplimiento.retrasado => (Colores.avisoFondo, Colores.avisoTexto),
    Cumplimiento.roboExtravio => (Colores.peligroFondo, Colores.peligro),
    Cumplimiento.desconocido => (
      Colores.encabezadoTabla,
      Colores.textoEtiqueta,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (fondo, texto) = colores(cumplimientoDe(prestamo));
    return PildoraEstado(
      texto: textoCumplimiento(prestamo),
      fondo: fondo,
      color: texto,
    );
  }
}

/// Píldora redondeada con icono opcional, alineada a la izquierda de su celda.
class PildoraEstado extends StatelessWidget {
  const PildoraEstado({
    super.key,
    required this.texto,
    required this.fondo,
    required this.color,
    this.icono,
  });

  final String texto;
  final Color fondo;
  final Color color;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: fondo,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icono != null) ...[
              Icon(icono, size: 14, color: color),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                texto,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
