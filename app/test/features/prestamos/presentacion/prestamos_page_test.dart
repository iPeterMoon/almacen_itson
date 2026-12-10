import 'dart:async';

import 'package:almacen_itson/arranque.dart';
import 'package:almacen_itson/core/archivos/guardador_archivos.dart';
import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/tema/tema.dart';
import 'package:almacen_itson/core/widgets/barra_navegacion.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/presentacion/prestamos_page.dart';
import 'package:almacen_itson/features/prestamos/presentacion/prestamos_rutas.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/historial_prestamos_tabla.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/panel_prestamos_activos.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/ventanilla_rutas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'prestamos_falsos.dart';

const _espera = Duration(milliseconds: 350);

Future<GoRouter> _abrir(
  WidgetTester tester,
  PrestamosRepoFalso repo, {
  GuardadorFalso? guardador,
}) async {
  // Tableta en vertical, ancho lógico de 800 como el prototipo. Más alta que el Figma
  // (1280) para que el panel completo, con paginador y botones, quepa sin desplazarse.
  tester.view.physicalSize = const Size(1200, 3300);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);

  final c = ProviderContainer(
    retry: reintentoProveedores,
    overrides: [
      proveedorPrestamosRepositorio.overrideWithValue(repo),
      proveedorGuardadorArchivos.overrideWithValue(
        guardador ?? GuardadorFalso(),
      ),
    ],
  );
  addTearDown(c.dispose);
  // Ventanilla y la boleta se sustituyen por pantallas simples: aquí solo importa
  // que la navegación llegue a ellas.
  final router = GoRouter(
    initialLocation: rutaPrestamos,
    routes: [
      ...rutasPrestamos,
      GoRoute(
        path: rutaHistorialEntregas,
        builder: (_, _) => const Scaffold(body: Text('Pantalla de Ventanilla')),
      ),
      GoRoute(
        path: rutaNuevaEntrega,
        builder: (_, _) =>
            const Scaffold(body: Text('Pantalla de nueva entrega')),
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _irAlHistorial(WidgetTester tester) async {
  await tester.tap(find.text('Historial de préstamos'));
  await tester.pumpAndSettle();
}

Future<void> _escribir(WidgetTester tester, String hint, String texto) async {
  await tester.enterText(find.widgetWithText(TextField, hint), texto);
  await tester.pump(_espera);
  await tester.pumpAndSettle();
}

Future<void> _buscarActivo(WidgetTester tester, String texto) =>
    _escribir(tester, PanelPrestamosActivos.hintBusqueda, texto);

// El color de la tarjeta va en su Material (así se ve el efecto al tocarla).
Color? _fondoTarjeta(WidgetTester tester, String titulo) {
  final tarjeta = find.ancestor(
    of: find.text(titulo),
    matching: find.byType(TarjetaNoDevuelto),
  );
  return tester
      .widget<Material>(
        find.descendant(of: tarjeta, matching: find.byType(Material)).first,
      )
      .color;
}

void main() {
  group('pantalla', () {
    testWidgets(
      'muestra el encabezado, las pestañas y Préstamos marcado en la barra',
      (tester) async {
        await _abrir(tester, PrestamosRepoFalso());

        expect(find.text('Préstamos'), findsWidgets);
        expect(find.text('Gestión de activos'), findsOneWidget);
        expect(find.text('Préstamos activos'), findsWidgets);
        expect(find.text('Historial de préstamos'), findsOneWidget);
        expect(find.byTooltip('Notificaciones'), findsOneWidget);
        expect(find.byTooltip('Cerrar sesión'), findsOneWidget);
        expect(find.text('Nuevo préstamo'), findsOneWidget);
        final barra = tester.widget<BarraNavegacionInferior>(
          find.byType(BarraNavegacionInferior),
        );
        expect(barra.actual, SeccionApp.prestamos);
      },
    );

    testWidgets('la barra inferior lleva a Ventanilla', (tester) async {
      final router = await _abrir(tester, PrestamosRepoFalso());

      await tester.tap(find.text('Ventanilla'));
      await tester.pumpAndSettle();

      expect(find.text('Pantalla de Ventanilla'), findsOneWidget);
      expect(router.state.matchedLocation, rutaHistorialEntregas);
    });

    testWidgets(
      '"Nuevo préstamo" abre la boleta y al regresar sigue en Préstamos',
      (tester) async {
        final router = await _abrir(tester, PrestamosRepoFalso());

        await tester.tap(find.text('Nuevo préstamo'));
        await tester.pumpAndSettle();
        expect(find.text('Pantalla de nueva entrega'), findsOneWidget);

        router.pop();
        await tester.pumpAndSettle();
        expect(find.byType(PrestamosPage), findsOneWidget);
      },
    );

    testWidgets('"Exportar Excel" aparece en las dos pestañas', (tester) async {
      await _abrir(tester, PrestamosRepoFalso());
      expect(find.text('Exportar Excel'), findsOneWidget);
      expect(find.byIcon(Icons.download_outlined), findsOneWidget);

      await _irAlHistorial(tester);
      expect(find.text('Exportar Excel'), findsOneWidget);
    });
  });

  group('Exportar Excel (AI-118)', () {
    Finder boton() => find.widgetWithText(OutlinedButton, 'Exportar Excel');

    Future<void> tocarExportar(WidgetTester tester) async {
      await tester.ensureVisible(boton());
      await tester.tap(boton());
      await tester.pumpAndSettle();
    }

    testWidgets(
      'en el panel exporta los activos con su búsqueda y avisa dónde quedó',
      (tester) async {
        final repo = PrestamosRepoFalso();
        final guardador = GuardadorFalso();
        await _abrir(tester, repo, guardador: guardador);
        await _buscarActivo(tester, 'taladro');

        await tocarExportar(tester);

        expect(repo.exportaciones.single, (
          vista: VistaExportacionPrestamos.panel,
          consulta: 'taladro',
        ));
        expect(guardador.nombres, ['prestamos-2026-12-06.xlsx']);
        expect(
          find.text('Se guardó prestamos-2026-12-06.xlsx en Descargas.'),
          findsOneWidget,
        );
      },
    );

    testWidgets('en el historial exporta el historial con su búsqueda', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);
      await _irAlHistorial(tester);
      await _escribir(
        tester,
        'Buscar por activo, equipo o solicitante',
        'fernanda',
      );

      await tocarExportar(tester);

      expect(repo.exportaciones.single, (
        vista: VistaExportacionPrestamos.historial,
        consulta: 'fernanda',
      ));
    });

    testWidgets(
      'mientras exporta el botón se desactiva y muestra un indicador',
      (tester) async {
        final repo = PrestamosRepoFalso()
          ..exportarPendiente = Completer<void>();
        await _abrir(tester, repo);

        await tester.ensureVisible(boton());
        await tester.tap(boton());
        await tester.pump();

        expect(tester.widget<OutlinedButton>(boton()).onPressed, isNull);
        expect(
          find.descendant(
            of: boton(),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        repo.exportarPendiente!.complete();
        await tester.pumpAndSettle();
        expect(tester.widget<OutlinedButton>(boton()).onPressed, isNotNull);
        expect(repo.exportaciones, hasLength(1));
      },
    );

    testWidgets('si el archivo se cortó avisa cuántos préstamos faltaron', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso()..totalExportado = 1200;
      await _abrir(tester, repo);

      await tocarExportar(tester);

      expect(
        find.text(
          'Se guardó prestamos-2026-12-06.xlsx en Descargas. Trae solo los '
          'primeros 1000 de 1200 préstamos; usa la búsqueda para exportar el resto.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('muestra el mensaje del error y deja volver a intentar', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso()
        ..errorExportar = const ErrorNegocio(
          ErrorNegocio.codigoSinConexion,
          ErrorNegocio.mensajeSinConexion,
        );
      await _abrir(tester, repo);

      await tocarExportar(tester);

      expect(find.text(ErrorNegocio.mensajeSinConexion), findsOneWidget);
      expect(tester.widget<OutlinedButton>(boton()).onPressed, isNotNull);
    });

    testWidgets('si no se pudo guardar el archivo lo dice', (tester) async {
      final guardador = GuardadorFalso()
        ..error = const ErrorNegocio(
          GuardadorArchivosDispositivo.codigoNoGuardado,
          GuardadorArchivosDispositivo.mensajeNoGuardado,
        );
      await _abrir(tester, PrestamosRepoFalso(), guardador: guardador);

      await tocarExportar(tester);

      expect(
        find.text(GuardadorArchivosDispositivo.mensajeNoGuardado),
        findsOneWidget,
      );
    });
  });

  group('pestaña Préstamos activos', () {
    testWidgets('respeta el Figma: buscador, tabla y "Equipo no devuelto"', (
      tester,
    ) async {
      await _abrir(tester, PrestamosRepoFalso());

      expect(find.text('Buscar préstamo activo'), findsOneWidget);
      expect(
        find.widgetWithText(TextField, PanelPrestamosActivos.hintBusqueda),
        findsOneWidget,
      );
      expect(find.text('Equipo no devuelto'), findsOneWidget);
      // La tabla solo trae los vigentes; "Préstamos activos" queda en la pestaña.
      expect(find.text('Préstamos vigentes'), findsOneWidget);
      expect(find.text('Préstamos activos'), findsOneWidget);
      for (final columna in PanelPrestamosActivos.encabezados) {
        expect(find.text(columna), findsOneWidget);
      }
      // Arriba el buscador, luego la tabla y al final el equipo no devuelto.
      final y = [
        'Buscar préstamo activo',
        'Fecha y hora préstamo',
        'Equipo no devuelto',
      ].map((t) => tester.getTopLeft(find.text(t)).dy).toList();
      expect(y, orderedEquals([...y]..sort()));
    });

    testWidgets('la tabla muestra los vigentes con "Quedan X días"', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);

      // Columna "Préstamo" (folio) y columna "Activo" (código del equipo).
      expect(find.text('PRE-2026-0020'), findsOneWidget);
      expect(find.text('ACT-020'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('PRE-2026-0020')).dx,
        lessThan(tester.getTopLeft(find.text('ACT-020')).dx),
      );
      expect(find.text('ACT-013'), findsOneWidget);
      expect(find.text('ACT-012'), findsNothing, reason: '8 filas por página');
      expect(find.text('Código'), findsNothing);
      // 2026-10-17T15:57Z en Hermosillo (UTC-7), con el formato del Figma.
      expect(find.text('08:57 a.m. 17/10/2026'), findsNWidgets(8));
      expect(find.text('Quedan 3 días'), findsNWidgets(8));
      // Solo los días que quedan, en una píldora azul (sin la palabra "Activo").
      expect(find.textContaining('Activo ·'), findsNothing);
      final pildora = tester.widget<Container>(
        find
            .ancestor(
              of: find.text('Quedan 3 días').first,
              matching: find.byType(Container),
            )
            .first,
      );
      expect((pildora.decoration as BoxDecoration?)?.color, Colores.infoFondo);
      // Hay 12 vigentes: no caben en una página, así que aparece el paginador.
      expect(find.text('Mostrando 8 de 12 registros'), findsOneWidget);
    });

    testWidgets('si los activos caben en una página no hay paginador', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso(
        activos: prestamosActivos().where((p) => p.id >= 16).toList(),
      );
      await _abrir(tester, repo);

      expect(find.text('Quedan 3 días'), findsNWidgets(5));
      expect(find.textContaining('Mostrando'), findsNothing);
      expect(find.text('Siguiente'), findsNothing);
    });

    testWidgets(
      '"Equipo no devuelto": próximos a vencer en amarillo y vencidos en rojo',
      (tester) async {
        await _abrir(tester, PrestamosRepoFalso());

        expect(find.byType(TarjetaNoDevuelto), findsNWidgets(8));
        // Activo · equipo arriba y, debajo, el folio del préstamo.
        expect(find.text('ACT-008 · Taladro'), findsOneWidget);
        expect(find.text('Préstamo PRE-2026-0008'), findsOneWidget);
        expect(find.text('Préstamo PRE-2026-0001'), findsOneWidget);
        expect(find.text('Se entrega hoy'), findsNWidgets(2));
        expect(find.text('ACT-006 · Sierra'), findsOneWidget);
        expect(find.text('Retraso de 2 días'), findsNWidgets(6));
        // Fecha prevista de devolución (2026-10-20T15:57Z en Hermosillo).
        expect(find.text('08:57 a.m. 20/10/2026'), findsNWidgets(8));
        expect(_fondoTarjeta(tester, 'ACT-008 · Taladro'), Colores.avisoFondo);
        expect(_fondoTarjeta(tester, 'ACT-006 · Sierra'), Colores.peligroFondo);
        // Primero los próximos a vencer.
        expect(
          tester.getTopLeft(find.text('ACT-007 · Taladro')).dy,
          lessThan(tester.getTopLeft(find.text('ACT-001 · Sierra')).dy),
        );
      },
    );

    testWidgets(
      'el buscador filtra la tabla y el equipo no devuelto por solicitante',
      (tester) async {
        final repo = PrestamosRepoFalso();
        await _abrir(tester, repo);

        await _buscarActivo(tester, 'mario');

        // La tabla busca con GET /prestamos/activos: todos los activos de Mario
        // (ids pares), de cualquier estado. Página 1: 20 a 10 vigentes, el 8 por
        // vencer y el 6 vencido.
        expect(repo.activosPedidos.last, (pagina: 1, consulta: 'mario'));
        expect(find.text('Mostrando 8 de 10 registros'), findsOneWidget);
        expect(find.text('Quedan 3 días'), findsNWidgets(6));
        expect(find.text('Vencido · Retraso de 2 días'), findsOneWidget);
        expect(find.text('Juan Soto'), findsNothing);
        // No devueltos de Mario: el 8 (próximo a vencer) y los vencidos 6, 4 y 2.
        expect(find.byType(TarjetaNoDevuelto), findsNWidgets(4));
      },
    );

    testWidgets('busca por código y por equipo', (tester) async {
      await _abrir(tester, PrestamosRepoFalso());

      await _buscarActivo(tester, 'act-015');
      expect(find.text('ACT-015'), findsOneWidget);
      expect(find.text('Quedan 3 días'), findsOneWidget);
      expect(
        find.text('Ningún equipo no devuelto coincide con la búsqueda.'),
        findsOneWidget,
      );

      // Las sierras están vencidas: al buscar también salen en la tabla, con su
      // retraso, porque la búsqueda incluye todos los préstamos activos.
      await _buscarActivo(tester, 'sierra');
      expect(find.text('Vencido · Retraso de 2 días'), findsNWidgets(6));
      expect(find.byType(TarjetaNoDevuelto), findsNWidgets(6));

      await _buscarActivo(tester, 'zzz');
      expect(
        find.text('No hay préstamos activos que coincidan con la búsqueda.'),
        findsOneWidget,
      );
    });

    testWidgets('buscar reinicia la paginación a la página 1', (tester) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(repo.pedidosTabla.last.pagina, 2);

      await _buscarActivo(tester, 'taladro');

      expect(repo.activosPedidos.last, (pagina: 1, consulta: 'taladro'));
      // Taladros activos: los 12 vigentes y los 2 por vencer.
      expect(find.text('Mostrando 8 de 14 registros'), findsOneWidget);
    });

    testWidgets('la "x" regresa a todos los préstamos activos', (tester) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);
      await _buscarActivo(tester, 'sierra');

      await tester.tap(find.byTooltip('Borrar búsqueda'));
      await tester.pumpAndSettle();

      expect(repo.pedidosTabla.last.consulta, '');
      expect(find.text('Mostrando 8 de 12 registros'), findsOneWidget);
      expect(find.byType(TarjetaNoDevuelto), findsNWidgets(8));
    });

    testWidgets('sin préstamos activos lo dice en las dos secciones', (
      tester,
    ) async {
      await _abrir(tester, PrestamosRepoFalso(activos: []));

      expect(find.text('No hay préstamos vigentes.'), findsOneWidget);
      expect(
        find.text('No hay equipo pendiente de devolución.'),
        findsOneWidget,
      );
    });

    testWidgets('si el servidor falla muestra su mensaje y "Reintentar"', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso()
        ..error = const ErrorNegocio(
          'SIN_CONEXION',
          'No se pudo conectar con el servidor.',
        );
      await _abrir(tester, repo);

      expect(
        find.text('No se pudo conectar con el servidor.'),
        findsNWidgets(2),
      );

      repo.error = null;
      await tester.tap(find.text('Reintentar').first);
      await tester.pumpAndSettle();
      expect(find.text('Mostrando 8 de 12 registros'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.byType(TarjetaNoDevuelto), findsNWidgets(8));
    });
  });

  group('pestaña Historial de préstamos', () {
    testWidgets('muestra los últimos préstamos con las columnas del Figma', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);

      await _irAlHistorial(tester);

      expect(find.text('Últimos préstamos'), findsOneWidget);
      expect(
        find.widgetWithText(
          TextField,
          'Buscar por activo, equipo o solicitante',
        ),
        findsOneWidget,
      );
      for (final columna in HistorialPrestamosTabla.encabezados) {
        expect(find.text(columna), findsOneWidget);
      }
      // Columna "Préstamo" (folio) y columna "Activo" (código del equipo).
      expect(find.text('PRE-2026-0030'), findsOneWidget);
      expect(find.text('900030'), findsOneWidget);
      expect(find.text('900019'), findsOneWidget);
      expect(find.text('900018'), findsNothing, reason: '12 filas por página');
      expect(find.text('Código'), findsNothing);
      // Fechas en Hermosillo con el formato del Figma.
      expect(find.text('08:40 a.m. 15/10/2026'), findsNWidgets(12));
      expect(
        find.text('09:50 a.m. 20/10/2026'),
        findsNWidgets(4),
      ); // 30, 27, 24 y 21
      // Sin devolución todavía: guion (la píldora dice el estado).
      expect(find.text('—'), findsNWidgets(8));
      expect(find.text('Mostrando 12 de 30 registros'), findsOneWidget);
      expect(repo.historialPedidos, [(pagina: 1, consulta: '')]);
    });

    testWidgets(
      'la píldora "Estado" dice si se devolvió a tiempo, tarde o si falta devolverlo',
      (tester) async {
        await _abrir(tester, PrestamosRepoFalso());
        await _irAlHistorial(tester);

        // Página 1: ids 30 a 19 (ver prestamosHistorial).
        expect(find.text('A tiempo'), findsNWidgets(2));
        expect(find.text('Tardío'), findsNWidgets(2));
        expect(find.text('Vencido'), findsNWidgets(2));
        expect(find.text('Vence hoy'), findsNWidgets(2));
        expect(find.text('Quedan 3 días'), findsNWidgets(4));

        Color? fondo(String texto) =>
            (tester
                        .widget<Container>(
                          find
                              .ancestor(
                                of: find.text(texto).first,
                                matching: find.byType(Container),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration?)
                ?.color;
        expect(fondo('A tiempo'), Colores.exitoFondo);
        expect(fondo('Tardío'), Colores.tardeFondo);
        expect(fondo('Vencido'), Colores.peligroFondo);
        expect(fondo('Vence hoy'), Colores.avisoFondo);
        expect(fondo('Quedan 3 días'), Colores.infoFondo);
      },
    );

    testWidgets('buscar reinicia la paginación a la página 1', (tester) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);
      await _irAlHistorial(tester);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(repo.historialPedidos.last.pagina, 2);

      await _escribir(
        tester,
        'Buscar por activo, equipo o solicitante',
        'podadora',
      );

      expect(repo.historialPedidos.last, (pagina: 1, consulta: 'podadora'));
      expect(find.text('Mostrando 5 de 5 registros'), findsOneWidget);
    });

    testWidgets('busca por código y por solicitante', (tester) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);
      await _irAlHistorial(tester);

      await _escribir(
        tester,
        'Buscar por activo, equipo o solicitante',
        '900025',
      );
      expect(find.text('Mostrando 1 de 1 registros'), findsOneWidget);

      await _escribir(
        tester,
        'Buscar por activo, equipo o solicitante',
        'fernanda',
      );
      expect(find.text('Mostrando 12 de 15 registros'), findsOneWidget);
    });

    testWidgets(
      'sin coincidencias muestra el mensaje y la "x" regresa al historial completo',
      (tester) async {
        final repo = PrestamosRepoFalso();
        await _abrir(tester, repo);
        await _irAlHistorial(tester);

        await _escribir(
          tester,
          'Buscar por activo, equipo o solicitante',
          'zzz',
        );
        expect(
          find.text(HistorialPrestamosTabla.mensajeSinCoincidencias),
          findsOneWidget,
        );

        await tester.tap(find.byTooltip('Borrar búsqueda'));
        await tester.pumpAndSettle();
        expect(repo.historialPedidos.last, (pagina: 1, consulta: ''));
        expect(find.text('Mostrando 12 de 30 registros'), findsOneWidget);
      },
    );

    testWidgets('sin préstamos registrados lo dice', (tester) async {
      await _abrir(tester, PrestamosRepoFalso(historial: []));
      await _irAlHistorial(tester);

      expect(
        find.text(HistorialPrestamosTabla.mensajeSinPrestamos),
        findsOneWidget,
      );
    });

    testWidgets(
      'al cambiar de pestaña y volver, la búsqueda y la página empiezan de cero',
      (tester) async {
        final repo = PrestamosRepoFalso();
        await _abrir(tester, repo);
        await _irAlHistorial(tester);
        await _escribir(
          tester,
          'Buscar por activo, equipo o solicitante',
          'destornillador',
        );
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Préstamos activos').first);
        await tester.pumpAndSettle();
        await _irAlHistorial(tester);

        expect(repo.historialPedidos.last, (pagina: 1, consulta: ''));
        final campo = tester.widget<TextField>(
          find.widgetWithText(
            TextField,
            'Buscar por activo, equipo o solicitante',
          ),
        );
        expect(campo.controller!.text, isEmpty);
        expect(find.text('Mostrando 12 de 30 registros'), findsOneWidget);
      },
    );
  });
}
