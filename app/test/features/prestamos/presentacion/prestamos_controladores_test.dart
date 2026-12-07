import 'dart:async';

import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/presentacion/historial_prestamos_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/panel_prestamos_controlador.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'prestamos_falsos.dart';

({ProviderContainer c, PrestamosRepoFalso repo}) _crear() {
  final repo = PrestamosRepoFalso();
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [proveedorPrestamosRepositorio.overrideWithValue(repo)],
  );
  addTearDown(c.dispose);
  // Los proveedores se descartan cuando nadie los escucha (autoDispose). En la app
  // los escucha la pestaña; aquí se escuchan a mano.
  c.listen(panelPrestamosProvider, (_, _) {});
  c.listen(equipoNoDevueltoProvider, (_, _) {});
  c.listen(historialPrestamosProvider, (_, _) {});
  return (c: c, repo: repo);
}

void main() {
  group('tabla de préstamos activos', () {
    test('pide solo los vigentes, en la página 1 y sin búsqueda', () async {
      final (:c, :repo) = _crear();

      final pagina = await c.read(panelPrestamosProvider.future);

      expect(repo.pedidosTabla.single, (
        pagina: 1,
        porPagina: PanelPrestamosControlador.porPagina,
        consulta: '',
        estado: SeguimientoPrestamo.vigente,
      ));
      expect(pagina.total, 12);
      expect(pagina.items, hasLength(8));
      expect(
        pagina.items.every((p) => p.seguimiento == SeguimientoPrestamo.vigente),
        isTrue,
      );
    });

    test('buscar reinicia la paginación a la página 1', () async {
      final (:c, :repo) = _crear();
      await c.read(panelPrestamosProvider.future);
      await c.read(panelPrestamosProvider.notifier).irAPagina(2);
      expect(repo.pedidosTabla.last.pagina, 2);

      c.read(consultaPrestamosActivosProvider.notifier).set('  mario ');
      final pagina = await c.read(panelPrestamosProvider.future);

      // Al buscar se usa GET /prestamos/activos (recepción, HU9), desde la página 1.
      expect(repo.activosPedidos.single, (pagina: 1, consulta: 'mario'));
      expect(pagina.pagina, 1);
      // Todos los activos de Mario (ids pares): vigentes, por vencer y vencidos.
      expect(pagina.total, 10);
    });

    test(
      'sin búsqueda (o con un solo carácter) la tabla sigue usando el panel',
      () async {
        final (:c, :repo) = _crear();
        await c.read(panelPrestamosProvider.future);

        c.read(consultaPrestamosActivosProvider.notifier).set('m');
        await c.read(panelPrestamosProvider.future);

        expect(repo.activosPedidos, isEmpty);
        expect(repo.pedidosTabla, hasLength(2));
      },
    );

    test('una respuesta vieja no pisa la de la página más reciente', () async {
      final (:c, :repo) = _crear();
      final panel = c.read(panelPrestamosProvider.notifier);
      await c.read(panelPrestamosProvider.future);

      repo.pendiente = Completer<void>();
      final vieja = panel.irAPagina(2);
      final nueva = panel.irAPagina(1);
      repo.pendiente!.complete();
      await Future.wait([vieja, nueva]);

      expect(c.read(panelPrestamosProvider).value!.pagina, 1);
    });

    test(
      'un error queda en el estado y "recargar" vuelve a pedir la misma página',
      () async {
        final (:c, :repo) = _crear();
        final panel = c.read(panelPrestamosProvider.notifier);
        await c.read(panelPrestamosProvider.future);
        repo.error = const ErrorNegocio('SIN_CONEXION', 'Sin conexión.');

        await panel.irAPagina(2);
        expect(c.read(panelPrestamosProvider).hasError, isTrue);

        repo.error = null;
        await panel.recargar();
        expect(repo.pedidosTabla.last.pagina, 2);
        expect(c.read(panelPrestamosProvider).value!.pagina, 2);
      },
    );

    test('al terminar una entrega se recarga desde la página 1', () async {
      final (:c, :repo) = _crear();
      await c.read(panelPrestamosProvider.future);
      await c.read(panelPrestamosProvider.notifier).irAPagina(2);

      c.read(entregasTerminadasProvider.notifier).avisar();
      await c.read(panelPrestamosProvider.future);

      expect(repo.pedidosTabla.last.pagina, 1);
    });

    test(
      'al dejar de usarse se descarta: vuelve a empezar sin búsqueda',
      () async {
        final repo = PrestamosRepoFalso();
        final c = ProviderContainer(
          overrides: [proveedorPrestamosRepositorio.overrideWithValue(repo)],
        );
        addTearDown(c.dispose);
        final sub = c.listen(panelPrestamosProvider, (_, _) {});
        await c.read(panelPrestamosProvider.future);
        c.read(consultaPrestamosActivosProvider.notifier).set('sierra');
        await c.read(panelPrestamosProvider.future);

        sub.close();
        await Future<void>.delayed(Duration.zero);
        c.listen(panelPrestamosProvider, (_, _) {});
        await c.read(panelPrestamosProvider.future);

        expect(c.read(consultaPrestamosActivosProvider), '');
        expect(repo.pedidosTabla.last.consulta, '');
        expect(repo.pedidosTabla.last.pagina, 1);
      },
    );
  });

  group('equipo no devuelto', () {
    test('trae los próximos a vencer primero y después los vencidos', () async {
      final (:c, :repo) = _crear();

      final equipo = await c.read(equipoNoDevueltoProvider.future);

      expect(equipo.total, 8);
      expect(equipo.prestamos.map((p) => p.seguimiento).toList(), [
        ...List.filled(2, SeguimientoPrestamo.proximoAVencer),
        ...List.filled(6, SeguimientoPrestamo.vencido),
      ]);
      final estados = repo.panelPedidos
          .where((p) => p.estado != SeguimientoPrestamo.vigente)
          .toList();
      expect(estados.map((p) => p.estado), [
        SeguimientoPrestamo.proximoAVencer,
        SeguimientoPrestamo.vencido,
      ]);
      expect(
        estados.every((p) => p.porPagina == maximoEquipoNoDevuelto),
        isTrue,
      );
    });

    test('usa la misma búsqueda que la tabla', () async {
      final (:c, :repo) = _crear();
      await c.read(equipoNoDevueltoProvider.future);

      c.read(consultaPrestamosActivosProvider.notifier).set('sierra');
      final equipo = await c.read(equipoNoDevueltoProvider.future);

      expect(equipo.total, 6);
      expect(
        equipo.prestamos.every(
          (p) => p.seguimiento == SeguimientoPrestamo.vencido,
        ),
        isTrue,
      );
      expect(repo.panelPedidos.last.consulta, 'sierra');
    });
  });

  group('historial de préstamos', () {
    test('empieza en la página 1 sin búsqueda, con 12 filas', () async {
      final (:c, :repo) = _crear();

      final pagina = await c.read(historialPrestamosProvider.future);

      expect(repo.historialPedidos.single, (pagina: 1, consulta: ''));
      expect(pagina.items, hasLength(12));
      expect(pagina.total, 30);
      expect(pagina.totalPaginas, 3);
    });

    test('buscar reinicia la paginación a la página 1', () async {
      final (:c, :repo) = _crear();
      final historial = c.read(historialPrestamosProvider.notifier);
      await c.read(historialPrestamosProvider.future);
      await historial.irAPagina(3);

      await historial.buscar('  podadora ');

      expect(repo.historialPedidos.last, (pagina: 1, consulta: 'podadora'));
      expect(historial.buscando, isTrue);
      expect(c.read(historialPrestamosProvider).value!.total, 5);
    });

    test('con un solo carácter no se considera búsqueda', () async {
      final (:c, repo: _) = _crear();
      final historial = c.read(historialPrestamosProvider.notifier);
      await c.read(historialPrestamosProvider.future);

      await historial.buscar('p');

      expect(historial.buscando, isFalse);
      expect(c.read(historialPrestamosProvider).value!.total, 30);
    });

    test('sin coincidencias queda una página vacía, no un error', () async {
      final (:c, repo: _) = _crear();
      final historial = c.read(historialPrestamosProvider.notifier);
      await c.read(historialPrestamosProvider.future);

      await historial.buscar('zzz');

      final estado = c.read(historialPrestamosProvider);
      expect(estado.hasError, isFalse);
      expect(estado.value!.total, 0);
    });
  });
}
