import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/archivos/guardador_archivos.dart';
import '../datos/prestamos_repositorio.dart';
import 'historial_prestamos_controlador.dart';
import 'panel_prestamos_controlador.dart';

/// Resultado de exportar préstamos a Excel (AI-118): qué archivo se guardó y dónde.
class ExportacionPrestamos {
  const ExportacionPrestamos({
    required this.nombre,
    required this.carpeta,
    required this.total,
    required this.recortado,
  });

  final String nombre;
  final String carpeta;

  /// Préstamos que cumplen el filtro (puede ser mayor que las filas del archivo).
  final int total;

  /// true si el archivo trae solo los primeros [ArchivoPrestamos.maximoFilas].
  final bool recortado;
}

/// HU10 E7 (AI-118): exporta a Excel los préstamos de la pestaña que se ve (panel
/// de activos o historial) con su búsqueda actual y los guarda en Descargas, igual
/// que el historial de boletas (AI-79).
///
/// Estado: `AsyncData(null)` antes de exportar; `AsyncLoading` mientras descarga y
/// guarda (la pantalla desactiva el botón); `AsyncData` con el resultado para avisar
/// dónde quedó el archivo; `AsyncError` con el error para mostrar su mensaje.
class ExportarPrestamosControlador
    extends AsyncNotifier<ExportacionPrestamos?> {
  @override
  FutureOr<ExportacionPrestamos?> build() => null;

  Future<void> exportar(VistaExportacionPrestamos vista) async {
    // Un segundo toque mientras se exporta no inicia otra descarga.
    if (state.isLoading) return;
    // La misma búsqueda con la que se pidió la tabla que está en pantalla.
    final consulta = switch (vista) {
      VistaExportacionPrestamos.panel => ref.read(
        consultaPrestamosActivosProvider,
      ),
      VistaExportacionPrestamos.historial =>
        ref.read(historialPrestamosProvider.notifier).consulta,
    };
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final archivo = await ref
          .read(proveedorPrestamosRepositorio)
          .exportar(vista: vista, consulta: consulta);
      final carpeta = await ref
          .read(proveedorGuardadorArchivos)
          .guardarEnDescargas(nombre: archivo.nombre, bytes: archivo.bytes);
      return ExportacionPrestamos(
        nombre: archivo.nombre,
        carpeta: carpeta,
        total: archivo.total,
        recortado: archivo.recortado,
      );
    });
  }
}

final exportarPrestamosProvider =
    AsyncNotifierProvider<ExportarPrestamosControlador, ExportacionPrestamos?>(
      ExportarPrestamosControlador.new,
    );
