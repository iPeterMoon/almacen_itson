import 'dart:async';

import 'package:almacen_itson/core/archivos/guardador_archivos.dart';
import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/presentacion/exportar_prestamos_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/historial_prestamos_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/panel_prestamos_controlador.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'prestamos_falsos.dart';

({ProviderContainer c, PrestamosRepoFalso repo, GuardadorFalso guardador})
_crear() {
  final repo = PrestamosRepoFalso();
  final guardador = GuardadorFalso();
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      proveedorPrestamosRepositorio.overrideWithValue(repo),
      proveedorGuardadorArchivos.overrideWithValue(guardador),
    ],
  );
  addTearDown(c.dispose);
  // En la app la pestaña escucha la búsqueda y el historial; aquí se escuchan a mano
  // para que no se descarten (autoDispose).
  c.listen(consultaPrestamosActivosProvider, (_, _) {});
  c.listen(historialPrestamosProvider, (_, _) {});
  return (c: c, repo: repo, guardador: guardador);
}

void main() {
  test('antes de exportar no hay resultado ni carga', () {
    final (:c, repo: _, guardador: _) = _crear();

    final estado = c.read(exportarPrestamosProvider);
    expect(estado.isLoading, isFalse);
    expect(estado.value, isNull);
  });

  test(
    'del panel exporta con la búsqueda de activos y guarda en Descargas',
    () async {
      final (:c, :repo, :guardador) = _crear();
      c.read(consultaPrestamosActivosProvider.notifier).set('  taladro ');

      await c
          .read(exportarPrestamosProvider.notifier)
          .exportar(VistaExportacionPrestamos.panel);

      expect(repo.exportaciones.single, (
        vista: VistaExportacionPrestamos.panel,
        consulta: 'taladro',
      ));
      expect(guardador.nombres, ['prestamos-2026-12-06.xlsx']);
      final resultado = c.read(exportarPrestamosProvider).value!;
      expect(resultado.nombre, 'prestamos-2026-12-06.xlsx');
      expect(resultado.carpeta, 'Descargas');
      expect(resultado.total, 3);
      expect(resultado.recortado, isFalse);
    },
  );

  test('del historial exporta con la búsqueda del historial', () async {
    final (:c, :repo, guardador: _) = _crear();
    await c.read(historialPrestamosProvider.future);
    await c.read(historialPrestamosProvider.notifier).buscar('fernanda');

    await c
        .read(exportarPrestamosProvider.notifier)
        .exportar(VistaExportacionPrestamos.historial);

    expect(repo.exportaciones.single, (
      vista: VistaExportacionPrestamos.historial,
      consulta: 'fernanda',
    ));
  });

  test('avisa si el archivo se cortó en el tope del servidor', () async {
    final (:c, :repo, guardador: _) = _crear();
    repo.totalExportado = ArchivoPrestamos.maximoFilas + 5;

    await c
        .read(exportarPrestamosProvider.notifier)
        .exportar(VistaExportacionPrestamos.historial);

    final resultado = c.read(exportarPrestamosProvider).value!;
    expect(resultado.recortado, isTrue);
    expect(resultado.total, ArchivoPrestamos.maximoFilas + 5);
  });

  test('un segundo toque mientras exporta no inicia otra descarga', () async {
    final (:c, :repo, guardador: _) = _crear();
    repo.exportarPendiente = Completer<void>();
    final exportar = c.read(exportarPrestamosProvider.notifier);

    final primera = exportar.exportar(VistaExportacionPrestamos.panel);
    expect(c.read(exportarPrestamosProvider).isLoading, isTrue);
    await exportar.exportar(VistaExportacionPrestamos.panel);
    repo.exportarPendiente!.complete();
    await primera;

    expect(repo.exportaciones, hasLength(1));
    expect(c.read(exportarPrestamosProvider).isLoading, isFalse);
  });

  test('si el servidor falla queda el error y no se guarda nada', () async {
    final (:c, :repo, :guardador) = _crear();
    repo.errorExportar = const ErrorNegocio(
      ErrorNegocio.codigoSinConexion,
      ErrorNegocio.mensajeSinConexion,
    );

    await c
        .read(exportarPrestamosProvider.notifier)
        .exportar(VistaExportacionPrestamos.panel);

    final estado = c.read(exportarPrestamosProvider);
    expect(estado.error, repo.errorExportar);
    expect(guardador.nombres, isEmpty);
  });

  test('si no se puede guardar queda el error del guardador', () async {
    final (:c, repo: _, :guardador) = _crear();
    guardador.error = const ErrorNegocio(
      GuardadorArchivosDispositivo.codigoNoGuardado,
      GuardadorArchivosDispositivo.mensajeNoGuardado,
    );

    await c
        .read(exportarPrestamosProvider.notifier)
        .exportar(VistaExportacionPrestamos.historial);

    expect(c.read(exportarPrestamosProvider).error, guardador.error);
  });

  test('después de un error se puede volver a exportar', () async {
    final (:c, :repo, :guardador) = _crear();
    repo.errorExportar = const ErrorNegocio('X', 'falló');
    final exportar = c.read(exportarPrestamosProvider.notifier);

    await exportar.exportar(VistaExportacionPrestamos.panel);
    repo.errorExportar = null;
    await exportar.exportar(VistaExportacionPrestamos.panel);

    expect(repo.exportaciones, hasLength(2));
    expect(guardador.nombres, hasLength(1));
    expect(c.read(exportarPrestamosProvider).hasError, isFalse);
  });
}
