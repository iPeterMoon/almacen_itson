import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/tema/tema.dart';
import '../../../core/widgets/barra_navegacion.dart';
import '../../ventanilla/presentacion/ventanilla_rutas.dart'
    show rutaNuevaEntrega;
import '../../ventanilla/presentacion/widgets/encabezado_ventanilla.dart';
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
                    // Como en el Figma, "Exportar Excel" solo va en el historial.
                    if (_pestana == PestanaPrestamos.historial) ...[
                      OutlinedButton.icon(
                        // Pendiente (HU10 E7): descargar el Excel del historial con
                        // GET /prestamos/exportar. Por ahora no hace nada.
                        onPressed: () {},
                        icon: const Icon(
                          Icons.download_outlined,
                          color: Colores.primario,
                        ),
                        label: const Text(
                          'Exportar Excel',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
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
