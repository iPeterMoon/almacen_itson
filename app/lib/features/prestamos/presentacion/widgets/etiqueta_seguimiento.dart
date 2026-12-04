import 'package:flutter/material.dart';

import '../../../../core/tema/tema.dart';
import '../../datos/prestamo.dart';

/// Indicador de estado de un préstamo activo (HU10 E1-E3), como en el Figma: verde
/// para "Activo · Quedan X días", amarillo para "Próximo a vencer" y rojo para
/// "Vencido · Retraso de X días". Además del color lleva un icono, para que el estado
/// no dependa solo del color.
class EtiquetaSeguimiento extends StatelessWidget {
  const EtiquetaSeguimiento({super.key, required this.prestamo});

  final PrestamoResumen prestamo;

  static (Color fondo, Color texto, IconData? icono) colores(
    SeguimientoPrestamo s,
  ) => switch (s) {
    SeguimientoPrestamo.vigente => (
      Colores.exitoFondo,
      Colores.exitoOscuro,
      null,
    ),
    SeguimientoPrestamo.proximoAVencer => (
      Colores.avisoFondo,
      Colores.avisoTexto,
      Icons.schedule,
    ),
    SeguimientoPrestamo.vencido => (
      Colores.peligroFondo,
      Colores.peligro,
      Icons.warning_amber_rounded,
    ),
    _ => (Colores.encabezadoTabla, Colores.textoEtiqueta, null),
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

/// Píldora "Estado" del historial, corta para no amontonar la tabla: "A tiempo"
/// (verde), "Tardío" (naranja), "Quedan 3 días" (azul), "Vence hoy"
/// (amarillo), "Vencido" (rojo) o "Robo/extravío" (gris). Cada estado tiene
/// un texto distinto, así que no depende solo del color. El detalle completo va en
/// el detalle del préstamo.
class EtiquetaCumplimiento extends StatelessWidget {
  const EtiquetaCumplimiento({super.key, required this.prestamo});

  final PrestamoResumen prestamo;

  static (Color fondo, Color texto) colores(Cumplimiento c) => switch (c) {
    Cumplimiento.aTiempo => (Colores.exitoFondo, Colores.exitoOscuro),
    Cumplimiento.tarde => (Colores.tardeFondo, Colores.tardeTexto),
    Cumplimiento.enPlazo => (Colores.infoFondo, Colores.primario),
    Cumplimiento.porVencer => (Colores.avisoFondo, Colores.avisoTexto),
    Cumplimiento.retrasado => (Colores.peligroFondo, Colores.peligro),
    Cumplimiento.roboExtravio || Cumplimiento.desconocido => (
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
