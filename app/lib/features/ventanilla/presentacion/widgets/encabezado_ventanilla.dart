import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/tema/tema.dart';
import '../../../alertas/presentacion/campana_avisos.dart';
import '../../../autenticacion/presentacion/sesion_controlador.dart';

/// Encabezado común de todas las pantallas de Ventanilla (Figma): título,
/// subtítulo, notificaciones y cierre de sesión. No lleva botón de regresar:
/// se sale con la barra de navegación inferior o con "Cancelar".
/// Otras secciones (Préstamos) lo reutilizan con su propio [titulo] y [subtitulo].
class EncabezadoVentanilla extends ConsumerWidget implements PreferredSizeWidget {
  const EncabezadoVentanilla({
    super.key,
    this.titulo = 'Ventanilla de entregas',
    this.subtitulo = 'Entrega de material y equipo',
  });

  final String titulo;
  final String subtitulo;

  @override
  Size get preferredSize => const Size.fromHeight(72);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppBar(
      automaticallyImplyLeading: false,
      toolbarHeight: 72,
      titleSpacing: 16,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
          Text(subtitulo, style: const TextStyle(fontSize: 13, color: Colores.textoSuave)),
        ],
      ),
      actions: [
        const CampanaAvisos(),
        const SizedBox(width: 12),
        _BotonEncabezado(
          tooltip: 'Cerrar sesión',
          icono: Icons.logout_outlined,
          onPressed: () => ref.read(controladorSesionProvider.notifier).cerrarSesion(),
        ),
        const SizedBox(width: 16),
      ],
    );
  }
}

/// Botón cuadrado con borde, como los del encabezado del Figma.
class _BotonEncabezado extends StatelessWidget {
  const _BotonEncabezado({required this.tooltip, required this.icono, required this.onPressed});

  final String tooltip;
  final IconData icono;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icono, color: Colores.textoEtiqueta),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: Colores.bordeCampo),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
