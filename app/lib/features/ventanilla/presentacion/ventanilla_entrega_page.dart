import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/widgets/componentes.dart';
import '../datos/dias_prestamo.dart';
import '../datos/modelos.dart';
import 'dialogos/dialogo_sugerencia_autorizacion.dart';
import 'dialogos/dialogo_stock_y_resumen.dart';
import 'entrega_controlador.dart';
import 'widgets/encabezado_ventanilla.dart';
import 'widgets/indicador_pasos.dart';
import 'widgets/paso_confirmacion.dart';
import 'widgets/paso_materiales.dart';
import 'widgets/paso_revision.dart';
import 'widgets/paso_solicitante.dart';

/// HU6: Nueva entrega en ventanilla (4 pasos). Ruta sugerida: /ventanilla/nueva-entrega
class VentanillaEntregaPage extends ConsumerStatefulWidget {
  const VentanillaEntregaPage({super.key});

  @override
  ConsumerState<VentanillaEntregaPage> createState() => _VentanillaEntregaPageState();
}

class _VentanillaEntregaPageState extends ConsumerState<VentanillaEntregaPage> {
  @override
  void initState() {
    super.initState();
    // Cada vez que se abre la pantalla se empieza una boleta limpia.
    Future.microtask(() => ref.read(entregaControllerProvider.notifier).reiniciar());
  }

  bool _revalidando = false;

  // Única forma de pasar al siguiente paso. Las herramientas de alguien sin registro se
  // quitan justo al avanzar, con el estado actual, para no perderlas si no se avanza.
  void _avanzar() {
    final c = ref.read(entregaControllerProvider.notifier);
    final e = ref.read(entregaControllerProvider);
    if (e.paso == 0 && e.sinRegistro && e.activos.isNotEmpty) {
      c.quitarActivos();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Se quitaron las herramientas: solo se prestan a personal registrado.')));
    }
    c.avanzar();
  }

  // Al salir del paso 1 con materiales ya agregados (se regresó a cambiar el
  // solicitante) se vuelven a validar con el nuevo solicitante. Los que ahora
  // rompen una regla vuelven a pedir el motivo; si se cancela, se quitan.
  Future<void> _siguiente() async {
    final c = ref.read(entregaControllerProvider.notifier);
    final e = ref.read(entregaControllerProvider);
    final mensajero = ScaffoldMessenger.of(context);
    if (e.paso != 0 || e.materiales.isEmpty) {
      _avanzar();
      return;
    }
    setState(() => _revalidando = true);
    try {
      final pendientes = await c.revalidarMateriales();
      for (final (item, alerta) in pendientes) {
        if (!mounted) return;
        final motivo = await showDialog<MotivoExcepcion>(
          context: context,
          builder: (_) => DialogoSugerenciaAutorizacion(
              material: item.material, cantidad: item.cantidad, unidad: item.unidad, alerta: alerta),
        );
        // Si la pantalla se cerró, la boleta actual ya puede ser otra.
        if (!mounted) return;
        if (motivo != null) {
          c.establecerMotivoExcepcion(item.material.codigo, motivo);
        } else {
          c.quitarMaterial(item.material.codigo);
          mensajero.showSnackBar(SnackBar(
              content: Text('Se quitó ${item.material.concepto}: requiere un motivo.')));
        }
      }
      if (!mounted) return;
      _avanzar();
    } on ErrorNegocio catch (err) {
      if (!mounted) return;
      mensajero.showSnackBar(SnackBar(content: Text(err.mensaje)));
    } catch (_) {
      if (!mounted) return;
      mensajero.showSnackBar(
          const SnackBar(content: Text('No se pudo conectar con el servidor.')));
    } finally {
      if (mounted) setState(() => _revalidando = false);
    }
  }

  void _salir() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> _alCambiar(EntregaState? anterior, EntregaState nuevo) async {
    final c = ref.read(entregaControllerProvider.notifier);
    if (nuevo.resumen != null && anterior?.resumen == null) {
      final accion = await mostrarDialogoResumen(context, nuevo.resumen!);
      c.reiniciar();
      if (accion == AccionResumen.volver && mounted) _salir();
    }
    if (!mounted) return;
    if (nuevo.stockInsuficiente != null && anterior?.stockInsuficiente == null) {
      final ajustar = await mostrarDialogoStock(context, nuevo.stockInsuficiente!);
      if (ajustar == true) {
        c.ajustarAStock();
      } else {
        c.descartarAvisoStock();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<EntregaState>(entregaControllerProvider, _alCambiar);
    final e = ref.watch(entregaControllerProvider);
    final c = ref.read(entregaControllerProvider.notifier);

    final cuerpo = switch (e.paso) {
      0 => const PasoSolicitante(),
      1 => const PasoMateriales(),
      2 => const PasoRevision(),
      _ => const PasoConfirmacion(),
    };

    return Scaffold(
      // Sin botón de regresar: se sale con "Cancelar" (paso 1) o al terminar la entrega.
      appBar: const EncabezadoVentanilla(),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                children: [
                  IndicadorPasos(actual: e.paso),
                  // Mientras se revalida no se edita el paso 1: los materiales quedarían
                  // validados con otro solicitante. ExcludeFocus cierra el teclado.
                  Expanded(
                    child: ExcludeFocus(
                      excluding: _revalidando,
                      child: AbsorbPointer(absorbing: _revalidando, child: cuerpo),
                    ),
                  ),
                  // HU8: explica por qué "Siguiente" está deshabilitado.
                  if (e.paso == 1 && e.hayDiasInvalidos)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: AvisoCaja(tipo: TipoAviso.error, mensaje: mensajeDiasInvalidos),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OutlinedButton(
                        onPressed: e.enviando ? null : (e.paso == 0 ? _salir : c.retroceder),
                        child: Text(e.paso == 0 ? 'Cancelar' : 'Atrás'),
                      ),
                      if (e.paso < 3)
                        FilledButton(
                          onPressed: e.puedeAvanzar() && !_revalidando ? _siguiente : null,
                          child: const Text('Siguiente'),
                        )
                      else
                        FilledButton(
                          onPressed: e.puedeConfirmar ? c.confirmar : null,
                          child: e.enviando
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Text('Confirmar Entrega'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
