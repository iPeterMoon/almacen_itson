import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errores/error_negocio.dart';
import '../../../../core/tema/tema.dart';
import '../../../../core/widgets/componentes.dart';
import '../../../ventanilla/datos/boletas_repositorio.dart'
    show formatearHoraFecha;
import '../../datos/prestamo.dart';
import '../historial_prestamos_controlador.dart';
import 'etiqueta_seguimiento.dart';
import 'prestamo_detalle_modal.dart';

/// Pestaña "Historial de préstamos" (HU10 E5): los últimos préstamos con el buscador
/// por código, equipo o solicitante y la tabla paginada.
class HistorialPrestamosTabla extends ConsumerStatefulWidget {
  const HistorialPrestamosTabla({super.key});

  /// "Préstamo" es el folio del préstamo y "Activo", el código del equipo.
  static const encabezados = [
    'Préstamo',
    'Activo',
    'Equipo',
    'Solicitante',
    'Fecha y hora préstamo',
    'Fecha y hora devolución',
    'Estado',
  ];

  /// Espera desde la última tecla antes de consultar, igual que los demás buscadores.
  static const esperaBusqueda = Duration(milliseconds: 300);

  static const mensajeSinCoincidencias =
      'No hay préstamos que coincidan con la búsqueda.';
  static const mensajeSinPrestamos = 'Aún no hay préstamos registrados.';

  @override
  ConsumerState<HistorialPrestamosTabla> createState() =>
      _HistorialPrestamosTablaState();
}

// Solo los caracteres que acepta el servidor en `q` (letras, números, espacios y
// . - / # '): así nunca se manda una búsqueda que respondería 400. Tampoco deja pasar emojis.
final _caracteresBusqueda = FilteringTextInputFormatter.allow(
  RegExp(r"[\p{L}\p{N} .\-/#']", unicode: true),
);

class _HistorialPrestamosTablaState
    extends ConsumerState<HistorialPrestamosTabla> {
  Timer? _espera;
  final _campo = TextEditingController();

  @override
  void dispose() {
    _espera?.cancel();
    _campo.dispose();
    super.dispose();
  }

  void _buscar(String texto) {
    _espera?.cancel();
    _espera = Timer(
      HistorialPrestamosTabla.esperaBusqueda,
      () => ref.read(historialPrestamosProvider.notifier).buscar(texto),
    );
  }

  // La "x" del campo regresa al historial completo sin esperar.
  void _limpiar() {
    _espera?.cancel();
    _campo.clear();
    ref.read(historialPrestamosProvider.notifier).buscar('');
  }

  @override
  Widget build(BuildContext context) {
    final historial = ref.watch(historialPrestamosProvider);

    return TarjetaSeccion(
      titulo: 'Últimos préstamos',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ValueListenableBuilder(
            valueListenable: _campo,
            builder: (context, valor, _) => TextField(
              controller: _campo,
              inputFormatters: [
                _caracteresBusqueda,
                LengthLimitingTextInputFormatter(100),
              ],
              onChanged: _buscar,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Buscar por activo, equipo o solicitante',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: valor.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Borrar búsqueda',
                        onPressed: _limpiar,
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          switch (historial) {
            AsyncData(:final value) => _Tabla(pagina: value),
            AsyncError(:final error) => _Error(error: error),
            _ => const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            ),
          },
        ],
      ),
    );
  }
}

/// Columna "Fecha y hora devolución": la fecha si ya se devolvió; si no, un guion
/// (la píldora de "Estado" dice si sigue sin devolver o se reportó).
String textoDevolucion(PrestamoResumen p) {
  if (p.devueltoEn != null) return formatearHoraFecha(p.devueltoEn);
  return '—';
}

class _Tabla extends ConsumerWidget {
  const _Tabla({required this.pagina});

  final PaginaPrestamos pagina;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controlador = ref.read(historialPrestamosProvider.notifier);
    if (pagina.total == 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(
            controlador.buscando
                ? HistorialPrestamosTabla.mensajeSinCoincidencias
                : HistorialPrestamosTabla.mensajeSinPrestamos,
            style: const TextStyle(color: Colores.textoSuave),
          ),
        ),
      );
    }
    return Column(
      children: [
        // HU10: tocar un préstamo abre el modal de detalle.
        TablaDatos(
          encabezados: HistorialPrestamosTabla.encabezados,
          flex: const [3, 2, 3, 3, 3, 3, 3],
          onTap: (fila) =>
              showPrestamoDetalleModalPorId(context, id: pagina.items[fila].id),
          // La última columna es la píldora de cumplimiento (a tiempo, tarde o sin devolver).
          celda: (fila, columna) => columna == 6
              ? EtiquetaCumplimiento(prestamo: pagina.items[fila])
              : null,
          filas: [
            for (final p in pagina.items)
              [
                p.folio,
                p.codigo,
                p.herramienta,
                p.custodio,
                p.prestadoEn == null ? '—' : formatearHoraFecha(p.prestadoEn),
                textoDevolucion(p),
                textoCumplimiento(p),
              ],
          ],
        ),
        PaginadorTabla(
          pagina: pagina.pagina,
          totalPaginas: pagina.totalPaginas,
          mostrando: pagina.items.length,
          total: pagina.total,
          onCambiar: controlador.irAPagina,
        ),
      ],
    );
  }
}

class _Error extends ConsumerWidget {
  const _Error({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mensaje = error is ErrorNegocio
        ? (error as ErrorNegocio).mensaje
        : 'No se pudo cargar el historial de préstamos.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AvisoCaja(tipo: TipoAviso.error, mensaje: mensaje),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: ref.read(historialPrestamosProvider.notifier).recargar,
          child: const Text('Reintentar'),
        ),
      ],
    );
  }
}
