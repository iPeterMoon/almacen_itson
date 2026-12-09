import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/tema/tema.dart';
import '../../../core/widgets/barra_navegacion.dart';
import '../../ventanilla/presentacion/ventanilla_rutas.dart'
    show rutaNuevaEntrega;
import '../../ventanilla/presentacion/widgets/encabezado_ventanilla.dart';
import '../datos/prestamos_repositorio.dart';
import 'exportar_prestamos_controlador.dart';
import 'widgets/historial_prestamos_tabla.dart';
import 'widgets/panel_prestamos_activos.dart';

/// Pestañas de la pantalla de Préstamos, en el orden del Figma.
enum PestanaPrestamos {
  activos('Préstamos activos'),
  historial('Historial de préstamos');

  const PestanaPrestamos(this.etiqueta);
  final String etiqueta;
}

/// HU10: pantalla de Préstamos con dos pestañas, el panel de préstamos activos y el
/// historial de préstamos, y el botón "Nuevo préstamo".
class PrestamosPage extends StatefulWidget {
  const PrestamosPage({
    super.key,
    this.pestanaInicial = PestanaPrestamos.activos,
  });

  final PestanaPrestamos pestanaInicial;

  @override
  State<PrestamosPage> createState() => _PrestamosPageState();
}

class _PrestamosPageState extends State<PrestamosPage> {
  late PestanaPrestamos _pestana = widget.pestanaInicial;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const EncabezadoVentanilla(
        titulo: 'Préstamos',
        subtitulo: 'Gestión de activos',
      ),
      bottomNavigationBar: const BarraNavegacionInferior(
        actual: SeccionApp.prestamos,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 568),
                    child: SelectorPestanas(
                      actual: _pestana,
                      onCambiar: (p) => setState(() => _pestana = p),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Cada pestaña es dueña de su búsqueda y su página: al cambiar de
                // pestaña se descartan (autoDispose) y al volver empiezan desde cero.
                switch (_pestana) {
                  PestanaPrestamos.activos => const PanelPrestamosActivos(),
                  PestanaPrestamos.historial => const HistorialPrestamosTabla(),
                },
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // AI-118: en las dos pestañas, con la búsqueda de la que se ve.
                    BotonExportarPrestamos(
                      vista: switch (_pestana) {
                        PestanaPrestamos.activos =>
                          VistaExportacionPrestamos.panel,
                        PestanaPrestamos.historial =>
                          VistaExportacionPrestamos.historial,
                      },
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      // SUPUESTO: los préstamos se registran con la boleta de
                      // Ventanilla (herramientas, HU8). Al terminar o cancelar se
                      // regresa aquí.
                      onPressed: () => context.push(rutaNuevaEntrega),
                      icon: const Icon(Icons.add),
                      label: const Text(
                        'Nuevo préstamo',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Aviso al terminar de exportar (AI-118): dónde quedó el archivo y, si se cortó en
/// el tope del servidor, cuántos préstamos no alcanzaron a entrar.
String mensajeExportacionPrestamos(ExportacionPrestamos r) {
  final guardado = 'Se guardó ${r.nombre} en ${r.carpeta}.';
  if (!r.recortado) return guardado;
  return '$guardado Trae solo los primeros ${ArchivoPrestamos.maximoFilas} de '
      '${r.total} préstamos; usa la búsqueda para exportar el resto.';
}

const mensajeErrorExportacionPrestamos =
    'No se pudieron exportar los préstamos. Intenta de nuevo.';

/// "Exportar Excel" (AI-118): descarga los préstamos de [vista] con la búsqueda
/// activa y los guarda en Descargas. Mientras exporta se desactiva y muestra un
/// indicador; al terminar avisa dónde quedó el archivo o muestra el error.
class BotonExportarPrestamos extends ConsumerWidget {
  const BotonExportarPrestamos({super.key, required this.vista});

  final VistaExportacionPrestamos vista;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(exportarPrestamosProvider, (anterior, estado) {
      // Solo se avisa cuando termina una exportación (de cargando a listo o error).
      if (anterior?.isLoading != true || estado.isLoading) return;
      final mensaje = switch (estado) {
        AsyncError(:final error) =>
          error is ErrorNegocio
              ? error.mensaje
              : mensajeErrorExportacionPrestamos,
        AsyncData(:final value?) => mensajeExportacionPrestamos(value),
        _ => null,
      };
      if (mensaje == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(mensaje),
            duration: const Duration(seconds: 6),
          ),
        );
    });
    final exportando = ref.watch(exportarPrestamosProvider).isLoading;

    return OutlinedButton.icon(
      onPressed: exportando
          ? null
          : () => ref.read(exportarPrestamosProvider.notifier).exportar(vista),
      icon: exportando
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_outlined, color: Colores.primario),
      label: const Text(
        'Exportar Excel',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Selector de pestañas del Figma: un riel azul claro donde la pestaña elegida es una
/// tarjeta blanca con sombra y la otra queda en texto azul tenue.
class SelectorPestanas extends StatelessWidget {
  const SelectorPestanas({
    super.key,
    required this.actual,
    required this.onCambiar,
  });

  final PestanaPrestamos actual;
  final ValueChanged<PestanaPrestamos> onCambiar;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colores.navegacionActual,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          for (final p in PestanaPrestamos.values)
            Expanded(
              child: _Pestana(
                texto: p.etiqueta,
                seleccionada: p == actual,
                onTap: () => onCambiar(p),
              ),
            ),
        ],
      ),
    );
  }
}

class _Pestana extends StatelessWidget {
  const _Pestana({
    required this.texto,
    required this.seleccionada,
    required this.onTap,
  });

  final String texto;
  final bool seleccionada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: seleccionada,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: seleccionada ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: seleccionada
              ? const [
                  BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          onTap: seleccionada ? null : onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 48,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              texto,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: seleccionada
                    ? Colores.texto
                    : Colores.primario.withValues(alpha: 0.45),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
