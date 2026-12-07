import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errores/error_negocio.dart';
import '../../../../core/tema/tema.dart';
import '../../../../core/widgets/componentes.dart';
import '../../../ventanilla/datos/boletas_repositorio.dart'
    show formatearHoraFecha;
import '../../datos/prestamo_detalle.dart';
import '../prestamo_detalle_controlador.dart';
import 'etiqueta_seguimiento.dart';
import 'registrar_devolucion_dialogo.dart';
import 'reportar_robo_extravio_dialogo.dart';

/// Barrier del modal: fondo oscuro semitransparente cubriendo toda la pantalla.
const _barrierColor = Color(0x66000000); // rgba(0,0,0,0.4)

/// Modal reutilizable de **Detalles de un préstamo** (HU10).
///
/// Soporta 4 estados (`[PrestamoDetalleEstado]`):
/// `vencido`, `enPrestamo`, `aTiempo`, `roboExtravio`.
/// Las etiquetas son HU10 de la app: `A tiempo`, `Quedan X días`, `Vence hoy`,
/// `Retraso de X días` (o de X horas si fue el mismo día), `Robo o extravío`.
/// Los colores son los del historial (`EtiquetaCumplimiento.colores`). Si está cerrado muestra **condición de devolución** o
/// **declaración de robo/extravío**. Estilos de la app (`Colores`, Material 3); no web.
///
/// Botones de un préstamo abierto: `onRegisterReturn` y `onReportLost`. Al abrir el
/// modal con `showPrestamoDetalleModal` o `showPrestamoDetalleModalPorId`, por
/// defecto abren "Registrar devolución" (HU9, `POST /prestamos/:id/devolucion`) y
/// "Registrar robo / extravío" (HU9 E4, `POST /prestamos/:id/robo-extravio`); quien
/// abre el modal puede pasar su propia acción en su lugar.
class PrestamoDetalleModal extends StatelessWidget {
  const PrestamoDetalleModal({
    super.key,
    required this.isOpen,
    required this.onClose,
    required this.loan,
    this.onRegisterReturn,
    this.onReportLost,
  }) : wrapInDialog = true;

  /// Si false no se muestra nada.
  final bool isOpen;

  /// Cierra (Cancelar/Cerrar/X + Escape + `Navigator.pop` en el helper).
  final VoidCallback onClose;

  /// Préstamo con su estado. (`loan`.)
  final PrestamoDetalle loan;

  /// Registrar devolución (HU9). Los helpers `show...` siempre la conectan (por
  /// defecto abren "Registrar devolución"). Solo si se usa el widget directamente
  /// y queda en null, el botón se ve deshabilitado con "Disponible próximamente".
  final VoidCallback? onRegisterReturn;

  /// Reportar robo/extravío (HU9 E4). Los helpers `show...` siempre la conectan
  /// (por defecto abren "Registrar robo / extravío"). Solo si se usa el widget
  /// directamente y queda en null, el botón se ve deshabilitado.
  final VoidCallback? onReportLost;

  /// Si false, no envuelve en `_ModalShell` (uso dentro de `_PrestamoDetalleModalPorId`).
  final bool wrapInDialog;

  const PrestamoDetalleModal.wrap({
    super.key,
    required this.onClose,
    required this.loan,
    this.onRegisterReturn,
    this.onReportLost,
  }) : isOpen = true,
       wrapInDialog = false;

  @override
  Widget build(BuildContext context) {
    if (!isOpen) return const SizedBox.shrink();
    final contenido = _contenido(context);
    if (!wrapInDialog) return contenido;
    return _ModalShell(onClose: onClose, child: contenido);
  }

  Widget _contenido(BuildContext context) {
    final estado = loan.estadoModal;
    final cerrado = loan.cerrado;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // --- Encabezado ---
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Detalle del préstamo',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: Colores.texto,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      loan.folio.isEmpty ? '—' : loan.folio,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colores.textoSuave,
                      ),
                    ),
                  ],
                ),
              ),
              _PildoraCumplimiento(loan: loan),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Cerrar',
                onPressed: onClose,
                icon: const Icon(Icons.close, color: Colores.textoSuave),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // --- Información general ---
          const Text(
            'Información general',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colores.textoEtiqueta,
            ),
          ),
          const SizedBox(height: 16),
          _Fila(label: 'Código de activo', valor: _o(loan.activo.codigo)),
          _Fila(label: 'Modelo', valor: _o(loan.activo.modelo)),
          _Fila(label: 'Número de serie', valor: _o(loan.activo.numeroSerie)),
          _Fila(label: 'Herramienta', valor: _o(loan.activo.nombre)),
          _Fila(label: 'Solicitante', valor: _solicitante(loan)),
          _Fila(
            label: 'Fecha y hora de préstamo',
            valor: _fecha(loan.prestadoEn),
          ),
          _Fila(label: 'Fecha prevista', valor: _fecha(loan.fechaPrevista)),
          _Fila(
            label: 'Fecha y hora de devolución',
            valor: loan.devueltoEn == null ? '—' : _fecha(loan.devueltoEn!),
          ),
          _Fila(
            label: 'Días de préstamo',
            valor: _diasTexto(loan.diasPrestamo),
          ),
          if (loan.boletaFolio != null && loan.boletaFolio!.isNotEmpty)
            _Fila(label: 'Boleta', valor: loan.boletaFolio!),
          if (loan.numeroSolicitud != null && loan.numeroSolicitud!.isNotEmpty)
            _Fila(label: 'Número de solicitud', valor: loan.numeroSolicitud!),
          // Estado de cumplimiento en una fila propia también (además de la píldora).
          _Fila(
            label: 'Estado de cumplimiento',
            valor: textoCumplimientoDetalle(loan),
          ),
          // --- Cerrado ---
          if (estado == PrestamoDetalleEstado.aTiempo &&
              loan.devolucion != null) ...[
            const SizedBox(height: 8),
            _CondicionDevolucionSeccion(loan: loan),
          ],
          if (estado == PrestamoDetalleEstado.roboExtravio) ...[
            const SizedBox(height: 8),
            _RoboExtravioSeccion(loan: loan),
          ],
          // --- Pie ---
          const SizedBox(height: 28),
          _Botones(
            estado: estado,
            cerrado: cerrado,
            onClose: onClose,
            onRegisterReturn: onRegisterReturn,
            onReportLost: onReportLost,
          ),
        ],
      ),
    );
  }
}

/// Overlay + Dialog centrado, bordes redondeados, fondo blanco, Escape cierra.
class _ModalShell extends StatelessWidget {
  const _ModalShell({required this.onClose, required this.child});

  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              onClose();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Dialog(
            backgroundColor: Colors.white,
            insetPadding: const EdgeInsets.all(24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Padding(padding: const EdgeInsets.all(32), child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Píldora de estado HU10. Reusa `PildoraEstado`. `Colores` de la app.
class _PildoraCumplimiento extends StatelessWidget {
  const _PildoraCumplimiento({required this.loan});

  final PrestamoDetalle loan;

  @override
  Widget build(BuildContext context) {
    // Mismos colores que la píldora del historial: verde a tiempo, naranja tardío,
    // azul en plazo, amarillo vence hoy/mañana, rojo vencido y gris robo/extravío.
    final (fondo, texto) = EtiquetaCumplimiento.colores(
      cumplimientoDetalle(loan),
    );
    return PildoraEstado(
      texto: textoCumplimientoDetalle(loan),
      fondo: fondo,
      color: texto,
    );
  }
}

/// Fila `label | valor`, fondo gris muy claro, 2 columnas iguales. Estilos de app.
class _Fila extends StatelessWidget {
  const _Fila({required this.label, required this.valor});

  final String label;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colores.filaAlterna,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: Colores.textoSuave),
            ),
          ),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.left,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colores.texto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// **Si ya se cerró (devuelto): condición de la devolución** (HU9 + HU10).
class _CondicionDevolucionSeccion extends StatelessWidget {
  const _CondicionDevolucionSeccion({required this.loan});

  /// Préstamo devuelto (trae `devolucion`).
  final PrestamoDetalle loan;

  @override
  Widget build(BuildContext context) {
    final devolucion = loan.devolucion!;
    final cond = devolucion.condicionTipo;
    // `CON_RETRASO` cuenta como retraso aunque los días calendario sean 0: en ese
    // caso el retraso se muestra en horas.
    final conRetraso = conRetrasoDetalle(loan);
    final (fondo, color) = EtiquetaCumplimiento.colores(
      cumplimientoDetalle(loan),
    );
    return TarjetaSeccion(
      titulo: 'Condición de la devolución',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Fila(label: 'Condición', valor: cond.etiqueta),
          if (devolucion.descripcionDano != null &&
              devolucion.descripcionDano!.isNotEmpty)
            _Fila(
              label: 'Descripción del daño',
              valor: devolucion.descripcionDano!,
            ),
          if (devolucion.observaciones != null &&
              devolucion.observaciones!.isNotEmpty)
            _Fila(label: 'Observaciones', valor: devolucion.observaciones!),
          _Fila(label: 'Folio de devolución', valor: _o(devolucion.folio)),
          _Fila(
            label: 'Fecha y hora de devolución',
            valor: _fecha(devolucion.devueltoEn),
          ),
          _Fila(
            label: 'Retraso',
            valor: conRetraso
                ? (duracionRetrasoDetalle(loan) ?? 'Con retraso')
                : 'Sin retraso',
          ),
          // Mismo texto y color que la píldora del encabezado: verde a tiempo,
          // naranja tardío.
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: PildoraEstado(
              texto: textoCumplimientoDetalle(loan),
              fondo: fondo,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// **Si ya se cerró (robo/extravío): declaración de robo/extravío.**
class _RoboExtravioSeccion extends StatelessWidget {
  const _RoboExtravioSeccion({required this.loan});

  final PrestamoDetalle loan;

  @override
  Widget build(BuildContext context) {
    final r = loan.reporteRobo;
    return TarjetaSeccion(
      titulo: 'Robo o extravío',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Gris, como en el historial.
          const PildoraEstado(
            texto: 'Robo o extravío',
            fondo: Colores.encabezadoTabla,
            color: Colores.textoEtiqueta,
          ),
          const SizedBox(height: 8),
          _Fila(label: 'Folio', valor: _o(r?.folio ?? '')),
          _Fila(
            label: 'Fecha y hora',
            valor: r == null ? '—' : _fecha(r.reportadoEn),
          ),
          // AI-103: datos del incidente (no existen en reportes anteriores).
          if (r?.tipo != null)
            _Fila(label: 'Tipo de incidente', valor: r!.tipo!.etiqueta),
          if (r?.cuandoOcurrio != null)
            _Fila(label: 'Fecha del incidente', valor: r!.cuandoOcurrio!),
          if (r?.lugar != null && r!.lugar!.trim().isNotEmpty)
            _Fila(label: 'Lugar del incidente', valor: r.lugar!),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: Colores.filaAlterna,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Declaración de robo/extravío',
                  style: TextStyle(fontSize: 13, color: Colores.textoSuave),
                ),
                const SizedBox(height: 6),
                Text(
                  r == null || r.declaracion.isEmpty ? '—' : r.declaracion,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colores.texto,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Botones extends StatelessWidget {
  const _Botones({
    required this.estado,
    required this.cerrado,
    required this.onClose,
    required this.onRegisterReturn,
    required this.onReportLost,
  });

  final PrestamoDetalleEstado estado;
  final bool cerrado;
  final VoidCallback onClose;
  final VoidCallback? onRegisterReturn;
  final VoidCallback? onReportLost;

  @override
  Widget build(BuildContext context) {
    final secundario = OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: Colores.texto,
      side: const BorderSide(color: Colores.bordeCampo),
      minimumSize: const Size(0, 42),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    final primario = FilledButton.styleFrom(
      backgroundColor: Colores.primario,
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 42),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );

    // Cerrado (a tiempo / robo): solo Cerrar, centrado.
    if (estado == PrestamoDetalleEstado.aTiempo ||
        estado == PrestamoDetalleEstado.roboExtravio) {
      return Align(
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220, minWidth: 160),
          child: OutlinedButton(
            style: secundario,
            onPressed: onClose,
            child: const Text('Cerrar'),
          ),
        ),
      );
    }

    // Abierto (en plazo, por vencer o vencido), como en el prototipo:
    // Cerrar · Registrar devolución · Robo / Extravío. Si quien abre el modal todavía
    // no conecta la acción, el botón se ve deshabilitado y lo explica al mantenerlo
    // presionado o pasar el cursor.
    final robo = TextButton.styleFrom(
      backgroundColor: Colores.peligroFondo,
      foregroundColor: Colores.peligro,
      disabledBackgroundColor: Colores.peligroFondo.withValues(alpha: 0.5),
      minimumSize: const Size(0, 42),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    );
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: OutlinedButton(
            style: secundario,
            onPressed: onClose,
            child: const Text('Cerrar'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 4,
          child: _ConExplicacion(
            disponible: onRegisterReturn != null,
            child: FilledButton(
              style: primario,
              onPressed: onRegisterReturn,
              child: const Text('Registrar devolución'),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 4,
          child: _ConExplicacion(
            disponible: onReportLost != null,
            child: TextButton(
              style: robo,
              onPressed: onReportLost,
              child: const Text('Robo / Extravío'),
            ),
          ),
        ),
      ],
    );
  }
}

/// Envuelve un botón de acción: si la acción aún no está conectada (botón
/// deshabilitado), muestra "Disponible próximamente" al pasar el cursor o
/// mantenerlo presionado.
class _ConExplicacion extends StatelessWidget {
  const _ConExplicacion({required this.disponible, required this.child});

  final bool disponible;
  final Widget child;

  @override
  Widget build(BuildContext context) => disponible
      ? child
      : Tooltip(message: 'Disponible próximamente', child: child);
}

// --- helpers ---

String _o(String s) => s.trim().isEmpty ? '—' : s;

// Solo el nombre: el id del trabajador es un dato interno, no se muestra.
String _solicitante(PrestamoDetalle p) =>
    p.solicitante.nombre.trim().isEmpty ? '—' : p.solicitante.nombre;

String _fecha(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '—';
  final texto = formatearHoraFecha(iso);
  return texto.trim().isEmpty ? '—' : texto;
}

// HU10 `X días`, con singular `1 día` (`Retraso de 1 día`, `Días de retraso: 1 día`).
String _diasTexto(int n) => n == 1 ? '1 día' : '$n días';

/// Abre el modal con un préstamo ya cargado.
Future<void> showPrestamoDetalleModal(
  BuildContext context, {
  required PrestamoDetalle loan,
  bool isOpen = true,
  VoidCallback? onClose,
  VoidCallback? onRegisterReturn,
  VoidCallback? onReportLost,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: _barrierColor,
    barrierDismissible: true,
    barrierLabel: 'Cerrar detalle del préstamo',
    builder: (ctx) => PrestamoDetalleModal(
      isOpen: isOpen,
      loan: loan,
      onRegisterReturn: () {
        final navegador = Navigator.of(ctx);
        navegador.pop();
        // HU9: por defecto abre "Registrar devolución" del préstamo.
        (onRegisterReturn ??
            () => mostrarRegistrarDevolucion(
              navegador.context,
              prestamo: loan,
            ))();
      },
      onReportLost: () {
        final navegador = Navigator.of(ctx);
        navegador.pop();
        // HU9 E4: por defecto abre "Registrar robo / extravío" del préstamo.
        (onReportLost ??
            () => mostrarReportarRoboExtravio(
              navegador.context,
              prestamo: loan,
            ))();
      },
      onClose: () {
        Navigator.of(ctx).pop();
        onClose?.call();
      },
    ),
  );
}

/// Abre el modal por id: **carga** `GET /prestamos/:id`, muestra **carga**, **error + Reintentar**.
Future<void> showPrestamoDetalleModalPorId(
  BuildContext context, {
  required int id,
  VoidCallback? onClose,
  VoidCallback? onRegisterReturn,
  VoidCallback? onReportLost,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: _barrierColor,
    barrierDismissible: true,
    barrierLabel: 'Cerrar detalle del préstamo',
    builder: (ctx) => _PrestamoDetalleModalPorId(
      id: id,
      onClose: () {
        Navigator.of(ctx).pop();
        onClose?.call();
      },
      onRegisterReturn: onRegisterReturn,
      onReportLost: onReportLost,
    ),
  );
}

class _PrestamoDetalleModalPorId extends ConsumerWidget {
  const _PrestamoDetalleModalPorId({
    required this.id,
    required this.onClose,
    this.onRegisterReturn,
    this.onReportLost,
  });

  final int id;
  final VoidCallback onClose;
  final VoidCallback? onRegisterReturn;
  final VoidCallback? onReportLost;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = proveedorPrestamoDetalle(id);
    final estado = ref.watch(provider);

    return _ModalShell(
      onClose: onClose,
      child: switch (estado) {
        AsyncData(:final value) => PrestamoDetalleModal.wrap(
          loan: value,
          onClose: onClose,
          onRegisterReturn: () {
            final navegador = Navigator.of(context);
            navegador.pop();
            // HU9: por defecto abre "Registrar devolución" del préstamo.
            (onRegisterReturn ??
                () => mostrarRegistrarDevolucion(
                  navegador.context,
                  prestamo: value,
                ))();
          },
          onReportLost: () {
            final navegador = Navigator.of(context);
            navegador.pop();
            // HU9 E4: por defecto abre "Registrar robo / extravío" del préstamo.
            (onReportLost ??
                () => mostrarReportarRoboExtravio(
                  navegador.context,
                  prestamo: value,
                ))();
          },
        ),
        AsyncError(:final error) => _ModalError(
          error: error,
          onClose: onClose,
          onReintentar: () => ref.invalidate(provider),
        ),
        _ => const _ModalCargando(),
      },
    );
  }
}

class _ModalCargando extends StatelessWidget {
  const _ModalCargando();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 48),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _ModalError extends StatelessWidget {
  const _ModalError({
    required this.error,
    required this.onClose,
    required this.onReintentar,
  });

  final Object error;
  final VoidCallback onClose;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final mensaje = error is ErrorNegocio
        ? (error as ErrorNegocio).mensaje
        : 'No se pudo cargar el detalle del préstamo.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Detalle del préstamo',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: Colores.texto,
          ),
        ),
        const SizedBox(height: 16),
        AvisoCaja(tipo: TipoAviso.error, mensaje: mensaje),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onClose,
                child: const Text('Cerrar'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: onReintentar,
                child: const Text('Reintentar'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
