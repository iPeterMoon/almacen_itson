import 'dart:async';
import 'dart:typed_data';

import 'package:almacen_itson/arranque.dart';
import 'package:almacen_itson/core/archivos/guardador_archivos.dart';
import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/tema/tema.dart';
import 'package:almacen_itson/core/widgets/barra_navegacion.dart';
import 'package:almacen_itson/core/widgets/componentes.dart';
import 'package:almacen_itson/features/ventanilla/datos/historial_entregas_repositorio.dart';
import 'package:almacen_itson/features/ventanilla/datos/modelos.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/exportar_historial_controlador.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/historial_entregas_controlador.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/historial_entregas_page.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/ventanilla_entrega_page.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/ventanilla_rutas.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

// 20 entregas, de la más reciente (folio 0020) a la más antigua (0001), como las
// ordena el servidor. Cada página devuelve su tramo. Como el servidor, filtra por
// solicitante o folio (parcial, sin distinguir mayúsculas) cuando la consulta tiene
// al menos 2 caracteres.
class _RepoFalso extends HistorialEntregasRepositorio {
  _RepoFalso({this.total = 20, this.error}) : super(Dio());

  int total;
  final ErrorNegocio? error;
  final List<int> paginasPedidas = [];
  final List<String> consultas = [];
  final List<DateTime?> desdes = [];
  final List<DateTime?> hastas = [];
  // Exportar (AI-79): filtros recibidos, total que responde, error y una espera opcional.
  final List<({String consulta, DateTime? desde, DateTime? hasta})>
  exportaciones = [];
  int totalExportado = 20;
  ErrorNegocio? errorExportar;
  Completer<void>? exportarPendiente;

  @override
  Future<ArchivoHistorial> exportar({
    String consulta = '',
    DateTime? desde,
    DateTime? hasta,
  }) async {
    exportaciones.add((consulta: consulta, desde: desde, hasta: hasta));
    await exportarPendiente?.future;
    if (errorExportar != null) throw errorExportar!;
    return ArchivoHistorial(
      nombre: 'historial-entregas-2026-11-25.xlsx',
      bytes: Uint8List.fromList([0x50, 0x4B]),
      total: totalExportado,
    );
  }

  @override
  Future<Pagina<EntregaHistorial>> listar({
    required int pagina,
    required int porPagina,
    String consulta = '',
    DateTime? desde,
    DateTime? hasta,
  }) async {
    paginasPedidas.add(pagina);
    consultas.add(consulta);
    desdes.add(desde);
    hastas.add(hasta);
    if (error != null) throw error!;
    final texto = consulta.trim().toLowerCase();
    final todas = [
      for (var i = 0; i < total; i++)
        EntregaHistorial(
          id: total - i,
          folio: 'ENT-2026-${(total - i).toString().padLeft(4, '0')}',
          solicitante: 'Solicitante ${total - i}',
          dependencia: i == 0 ? null : 'Servicios Generales',
          entregadoEn: '2026-10-20T15:35:00Z',
          supervisor: i == 0 ? null : 'Carlos Mendoza Ruiz',
        ),
    ];
    var filtradas = texto.length < 2
        ? todas
        : todas
              .where(
                (e) =>
                    e.folio.toLowerCase().contains(texto) ||
                    e.solicitante.toLowerCase().contains(texto),
              )
              .toList();
    if (desde != null || hasta != null) {
      bool enRango(EntregaHistorial e) {
        final f = DateTime.parse(e.entregadoEn!).toUtc();
        final dia = DateTime(f.year, f.month, f.day);
        return (desde == null || !dia.isBefore(desde)) &&
            (hasta == null || !dia.isAfter(hasta));
      }

      filtradas = filtradas.where(enRango).toList();
    }
    final inicio = (pagina - 1) * porPagina;
    return Pagina(
      items: filtradas.skip(inicio).take(porPagina).toList(),
      total: filtradas.length,
      pagina: pagina,
      porPagina: porPagina,
    );
  }
}

// Guarda en memoria en lugar de escribir en Descargas.
class _GuardadorFalso implements GuardadorArchivos {
  final List<String> nombres = [];

  @override
  Future<String> guardarEnDescargas({
    required String nombre,
    required Uint8List bytes,
  }) async {
    nombres.add(nombre);
    return 'Descargas';
  }
}

Future<(ProviderContainer, GoRouter)> _abrir(
  WidgetTester tester,
  _RepoFalso repo, {
  _GuardadorFalso? guardador,
}) async {
  // Tableta en vertical, ancho lógico de 800 como el prototipo.
  tester.view.physicalSize = const Size(1200, 1920);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);

  // Mismos reintentos que la app: un ErrorNegocio no se reintenta solo.
  final c = ProviderContainer(
    retry: reintentoProveedores,
    overrides: [
      proveedorHistorialEntregasRepositorio.overrideWithValue(repo),
      proveedorGuardadorArchivos.overrideWithValue(
        guardador ?? _GuardadorFalso(),
      ),
    ],
  );
  addTearDown(c.dispose);
  final router = GoRouter(
    initialLocation: rutaHistorialEntregas,
    routes: rutasVentanilla,
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return (c, router);
}

void main() {
  testWidgets(
    'muestra la tabla con las columnas del Figma, de la más reciente a la más antigua',
    (tester) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);

      expect(find.text('Historial de entregas'), findsOneWidget);
      for (final columna in HistorialEntregasPage.encabezados) {
        expect(find.text(columna), findsOneWidget);
      }
      expect(find.text('ENT-2026-0020'), findsOneWidget);
      expect(find.text('ENT-2026-0012'), findsOneWidget);
      expect(
        find.text('ENT-2026-0011'),
        findsNothing,
        reason: 'solo 9 filas por página',
      );
      // Primera fila arriba: la más reciente.
      expect(
        tester.getTopLeft(find.text('ENT-2026-0020')).dy,
        lessThan(tester.getTopLeft(find.text('ENT-2026-0019')).dy),
      );
      expect(find.text('Solicitante 19'), findsOneWidget);
      expect(find.text('20/10/2026 08:35 a.m.'), findsNWidgets(9));
      // Sin dependencia ni supervisor se muestra un guion.
      expect(find.text('—'), findsNWidgets(2));
      expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);
      expect(repo.paginasPedidas, [1]);
    },
  );

  testWidgets(
    'la paginación pide la página siguiente y actualiza el total mostrado',
    (tester) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('ENT-2026-0011'), findsOneWidget);
      expect(find.text('ENT-2026-0020'), findsNothing);

      await tester.tap(find.text('3'));
      await tester.pumpAndSettle();
      expect(find.text('ENT-2026-0002'), findsOneWidget);
      expect(find.text('Mostrando 2 de 20 registros'), findsOneWidget);
      final paginador = tester.widget<PaginadorTabla>(
        find.byType(PaginadorTabla),
      );
      expect(paginador.pagina, 3);
      expect(paginador.totalPaginas, 3);

      await tester.tap(find.text('Anterior'));
      await tester.pumpAndSettle();
      expect(find.text('ENT-2026-0011'), findsOneWidget);
      expect(repo.paginasPedidas, [1, 2, 3, 2]);
    },
  );

  testWidgets(
    '"+ Nueva entrega" abre el registro de entrega con el estado reiniciado',
    (tester) async {
      final (c, _) = await _abrir(tester, _RepoFalso());
      // Restos de una boleta anterior que no se terminó.
      c.read(entregaControllerProvider.notifier)
        ..seleccionarSolicitante(
          const Solicitante(
            id: '1',
            nombre: 'Pedro',
            dependencia: 'SG',
            tipo: 'ITSON',
            zona: 'Taller',
          ),
        )
        ..avanzar();
      expect(c.read(entregaControllerProvider).paso, 1);

      await tester.tap(find.widgetWithText(FilledButton, '+ Nueva entrega'));
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.byType(VentanillaEntregaPage), findsOneWidget);
      expect(c.read(entregaControllerProvider).paso, 0);
      expect(c.read(entregaControllerProvider).materiales, isEmpty);
    },
  );

  testWidgets(
    'al volver de una entrega terminada el historial se recarga desde la página 1',
    (tester) async {
      final repo = _RepoFalso();
      final (c, router) = await _abrir(tester, repo);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, '+ Nueva entrega'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      // La entrega termina (el controlador de entrega avisa) y se vuelve a ventanilla.
      repo.total = 21;
      c.read(entregasTerminadasProvider.notifier).avisar();
      router.pop();
      await tester.pumpAndSettle();

      expect(find.byType(HistorialEntregasPage), findsOneWidget);
      expect(repo.paginasPedidas, [1, 2, 1]);
      expect(find.text('ENT-2026-0021'), findsOneWidget);
      expect(find.text('Mostrando 9 de 21 registros'), findsOneWidget);
    },
  );

  testWidgets('volver sin terminar una entrega no vuelve a consultar', (
    tester,
  ) async {
    final repo = _RepoFalso();
    final (_, router) = await _abrir(tester, repo);

    await tester.tap(find.widgetWithText(FilledButton, '+ Nueva entrega'));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    router.pop();
    await tester.pumpAndSettle();

    expect(repo.paginasPedidas, [1]);
  });

  testWidgets(
    'muestra encabezado, importar/exportar Excel, subtítulo y barra inferior del Figma',
    (tester) async {
      await _abrir(tester, _RepoFalso());

      expect(
        find.text('Registro de entregas de material y/o equipos.'),
        findsOneWidget,
      );
      expect(
        find.text('Importar entregas anteriores desde Excel'),
        findsOneWidget,
      );
      expect(find.text('Exportar Excel'), findsOneWidget);
      expect(find.byTooltip('Notificaciones'), findsOneWidget);
      expect(find.byTooltip('Cerrar sesión'), findsOneWidget);
      final barra = tester.widget<BarraNavegacionInferior>(
        find.byType(BarraNavegacionInferior),
      );
      expect(barra.actual, SeccionApp.ventanilla);
      for (final s in SeccionApp.values) {
        expect(find.text(s.etiqueta), findsOneWidget);
      }
      expect(find.byType(BackButton), findsNothing);
    },
  );

  testWidgets('nueva entrega no muestra el botón de regresar del encabezado', (
    tester,
  ) async {
    await _abrir(tester, _RepoFalso());

    await tester.tap(find.widgetWithText(FilledButton, '+ Nueva entrega'));
    await tester.pumpAndSettle(const Duration(seconds: 1));

    expect(find.byType(VentanillaEntregaPage), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Ventanilla de entregas'), findsOneWidget);
  });

  testWidgets('sin entregas muestra el mensaje de historial vacío', (
    tester,
  ) async {
    await _abrir(tester, _RepoFalso(total: 0));

    expect(find.text('Aún no hay entregas registradas.'), findsOneWidget);
    expect(find.byType(TablaDatos), findsNothing);
    expect(
      find.widgetWithText(FilledButton, '+ Nueva entrega'),
      findsOneWidget,
    );
  });

  testWidgets('un error del servidor muestra su mensaje y permite reintentar', (
    tester,
  ) async {
    final repo = _RepoFalso(
      error: const ErrorNegocio('SIN_PERMISO', 'No tienes permiso.'),
    );
    await _abrir(tester, repo);

    expect(find.text('No tienes permiso.'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(repo.paginasPedidas, [1, 1]);
  });

  group('buscador', () {
    Finder campo() => find.byType(TextField);

    Future<void> escribir(WidgetTester tester, String texto) async {
      await tester.enterText(campo(), texto);
      await tester.pump(HistorialEntregasPage.esperaBusqueda);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'buscar por nombre del solicitante filtra la tabla y vuelve a la página 1',
      (tester) async {
        final repo = _RepoFalso();
        await _abrir(tester, repo);
        await tester.tap(find.text('Siguiente'));
        await tester.pumpAndSettle();

        await escribir(tester, 'solicitante 1');

        // "Solicitante 1" y de "Solicitante 10" a "Solicitante 19".
        expect(repo.consultas.last, 'solicitante 1');
        expect(repo.paginasPedidas.last, 1);
        expect(find.text('Solicitante 19'), findsOneWidget);
        expect(find.text('Solicitante 20'), findsNothing);
        expect(find.text('Mostrando 9 de 11 registros'), findsOneWidget);
        expect(
          tester.widget<PaginadorTabla>(find.byType(PaginadorTabla)).pagina,
          1,
        );
      },
    );

    testWidgets('buscar por folio muestra solo esa boleta', (tester) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);

      await escribir(tester, 'ent-2026-0007');

      expect(repo.consultas.last, 'ent-2026-0007');
      expect(find.text('ENT-2026-0007'), findsOneWidget);
      expect(find.text('ENT-2026-0020'), findsNothing);
      expect(find.text('Mostrando 1 de 1 registros'), findsOneWidget);
    });

    testWidgets('sin coincidencias muestra el mensaje en lugar de la tabla', (
      tester,
    ) async {
      await _abrir(tester, _RepoFalso());

      await escribir(tester, 'Zacarías');

      expect(
        find.text('No hay boletas que coincidan con la búsqueda'),
        findsOneWidget,
      );
      expect(find.byType(TablaDatos), findsNothing);
      expect(find.byType(PaginadorTabla), findsNothing);
      expect(find.text('Aún no hay entregas registradas.'), findsNothing);
    });

    testWidgets('espera a que se deje de escribir antes de consultar', (
      tester,
    ) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);

      await tester.enterText(campo(), 'EN');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(campo(), 'ENT');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(campo(), 'ENT-2026-0003');
      expect(repo.consultas, [
        '',
      ], reason: 'aún no pasan 300 ms desde la última tecla');

      await tester.pump(HistorialEntregasPage.esperaBusqueda);
      await tester.pumpAndSettle();
      expect(repo.consultas, ['', 'ENT-2026-0003']);
    });

    testWidgets('al borrar el texto regresa al historial completo', (
      tester,
    ) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);
      await escribir(tester, 'Zacarías');
      expect(
        find.text('No hay boletas que coincidan con la búsqueda'),
        findsOneWidget,
      );

      await escribir(tester, '');

      expect(repo.consultas.last, '');
      expect(find.text('ENT-2026-0020'), findsOneWidget);
      expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);
    });

    testWidgets('la "x" del campo borra la búsqueda sin esperar', (
      tester,
    ) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);
      await escribir(tester, 'ENT-2026-0007');

      await tester.tap(find.byTooltip('Borrar búsqueda'));
      await tester.pumpAndSettle();

      expect(find.text('ENT-2026-0020'), findsOneWidget);
      expect(find.byTooltip('Borrar búsqueda'), findsNothing);
      expect(repo.consultas, ['', 'ENT-2026-0007', '']);
    });

    testWidgets('la paginación conserva la búsqueda', (tester) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);
      await escribir(tester, 'solicitante 1');

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      expect(repo.consultas.last, 'solicitante 1');
      expect(find.text('Solicitante 1'), findsOneWidget);
      expect(find.text('Mostrando 2 de 11 registros'), findsOneWidget);
    });

    testWidgets('no deja escribir caracteres que el servidor rechaza', (
      tester,
    ) async {
      await _abrir(tester, _RepoFalso());

      await tester.enterText(campo(), 'Pérez; <ENT> 😀');

      expect(tester.widget<TextField>(campo()).controller!.text, 'Pérez ENT ');
    });
  });

  group('filtro por fecha inline', () {
    // AI-93: el botón del calendario va fuera del buscador, a su lado, y abre y cierra
    // la sección de fechas (por periodo o por fecha exacta).
    Finder botonFechas() => find.byTooltip('Filtrar por fecha');
    Finder buscador() =>
        find.widgetWithText(TextField, 'Buscar por solicitante o folio');
    Finder campo(String texto) => find.widgetWithText(OutlinedButton, texto);
    Finder diaDelCalendario(int dia) => find.descendant(
      of: find.byType(CalendarDatePicker),
      matching: find.text('$dia'),
    );
    OutlinedButton estiloFechas(WidgetTester tester) =>
        tester.widget<OutlinedButton>(
          find.descendant(
            of: botonFechas(),
            matching: find.byType(OutlinedButton),
          ),
        );
    Color bordeFechas(WidgetTester tester) =>
        estiloFechas(tester).style!.side!.resolve({})!.color;
    String formato(DateTime f) =>
        '${f.day.toString().padLeft(2, '0')}/'
        '${f.month.toString().padLeft(2, '0')}/${f.year}';

    Future<void> tocar(WidgetTester tester, Finder objetivo) async {
      await tester.tap(objetivo);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'el botón de fechas está fuera del buscador, a su derecha y con la misma altura (AI-93)',
      (tester) async {
        await _abrir(tester, _RepoFalso());

        expect(botonFechas(), findsOneWidget);
        expect(
          find.descendant(of: buscador(), matching: botonFechas()),
          findsNothing,
          reason: 'el calendario ya no es parte del campo de texto',
        );
        final rectCampo = tester.getRect(buscador());
        final rectBoton = tester.getRect(botonFechas());
        expect(rectBoton.left, greaterThan(rectCampo.right));
        expect(rectBoton.height, rectCampo.height);
        // Dentro del campo solo queda la "x" de borrar, y solo cuando hay texto.
        expect(
          find.descendant(of: buscador(), matching: find.byType(IconButton)),
          findsNothing,
        );
        await tester.enterText(buscador(), 'ab');
        await tester.pump();
        expect(
          find.descendant(
            of: buscador(),
            matching: find.byTooltip('Borrar búsqueda'),
          ),
          findsOneWidget,
        );
        await tester.pump(HistorialEntregasPage.esperaBusqueda);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'el botón de fechas abre la sección con Desde y Hasta, y la vuelve a cerrar',
      (tester) async {
        final repo = _RepoFalso();
        await _abrir(tester, repo);
        expect(campo('Desde'), findsNothing);
        expect(campo('Hasta'), findsNothing);

        await tocar(tester, botonFechas());

        // Al abrirla se ven los dos campos, aún sin ninguna fecha elegida.
        expect(campo('Desde'), findsOneWidget);
        expect(campo('Hasta'), findsOneWidget);
        expect(find.text('Periodo'), findsOneWidget);
        expect(find.text('Fecha exacta'), findsOneWidget);
        expect(find.byType(CalendarDatePicker), findsNothing);
        expect(
          tester.getSemantics(botonFechas()),
          isSemantics(isExpanded: true),
        );
        // "Periodo / Fecha exacta" usa las píldoras de filtro de la app, a la derecha y
        // alineadas con el botón del calendario; "Filtrar por:" queda a la izquierda.
        Finder pildora(String texto) =>
            find.widgetWithText(PildoraFiltro, texto);
        expect(pildora('Periodo'), findsOneWidget);
        expect(pildora('Fecha exacta'), findsOneWidget);
        expect(
          tester.getRect(pildora('Fecha exacta')).right,
          moreOrLessEquals(tester.getRect(botonFechas()).right, epsilon: 1),
        );
        expect(
          tester.getRect(pildora('Periodo')).left,
          greaterThan(tester.getRect(find.text('Filtrar por:')).right),
        );
        expect(
          tester.getRect(pildora('Periodo')).height,
          tester.getRect(botonFechas()).height,
        );
        expect(
          tester.widget<PildoraFiltro>(pildora('Periodo')).seleccionada,
          isTrue,
        );
        expect(
          tester.widget<PildoraFiltro>(pildora('Fecha exacta')).seleccionada,
          isFalse,
        );

        await tocar(tester, botonFechas());

        expect(campo('Desde'), findsNothing);
        expect(campo('Hasta'), findsNothing);
        expect(find.text('Periodo'), findsNothing);
        expect(
          tester.getSemantics(botonFechas()),
          isSemantics(isExpanded: false),
        );
        expect(repo.desdes.last, isNull, reason: 'abrir y cerrar no filtra');
      },
    );

    testWidgets('cerrar la sección también cierra el calendario', (
      tester,
    ) async {
      await _abrir(tester, _RepoFalso());
      await tocar(tester, botonFechas());
      await tocar(tester, campo('Desde'));
      expect(find.byType(CalendarDatePicker), findsOneWidget);

      await tocar(tester, botonFechas());
      expect(find.byType(CalendarDatePicker), findsNothing);

      // Al volver a abrir solo se ven los campos, no el calendario de antes.
      await tocar(tester, botonFechas());
      expect(find.byType(CalendarDatePicker), findsNothing);
      expect(campo('Desde'), findsOneWidget);
    });

    testWidgets(
      'cerrar la sección quita el filtro y vuelve al historial completo',
      (tester) async {
        final repo = _RepoFalso();
        await _abrir(tester, repo);
        final hoy = DateTime.now();
        expect(bordeFechas(tester), isNot(Colores.primario));

        await tocar(tester, botonFechas());
        await tocar(tester, campo('Desde'));
        await tocar(tester, diaDelCalendario(1));
        expect(repo.desdes.last, DateTime(hoy.year, hoy.month, 1));
        expect(bordeFechas(tester), Colores.primario);

        await tocar(tester, botonFechas());

        expect(repo.desdes.last, isNull);
        expect(repo.hastas.last, isNull);
        expect(repo.paginasPedidas.last, 1);
        expect(bordeFechas(tester), isNot(Colores.primario));
        expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);

        // Al volver a abrir, los campos aparecen vacíos.
        await tocar(tester, botonFechas());
        expect(campo('Desde'), findsOneWidget);
        expect(campo('Hasta'), findsOneWidget);
      },
    );

    testWidgets('cerrar la sección en fecha exacta también quita el filtro', (
      tester,
    ) async {
      final repo = _RepoFalso();
      final (c, _) = await _abrir(tester, repo);
      await c
          .read(historialEntregasProvider.notifier)
          .filtrarPorFechas(
            DateTime(2026, 10, 20),
            hasta: DateTime(2026, 10, 20),
          );
      await tester.pumpAndSettle();
      await tocar(tester, botonFechas());
      expect(campo('20/10/2026'), findsOneWidget);

      await tocar(tester, botonFechas());

      expect(repo.desdes.last, isNull);
      expect(repo.hastas.last, isNull);
    });

    testWidgets('cerrar la sección sin fechas no vuelve a consultar', (
      tester,
    ) async {
      final repo = _RepoFalso();
      await _abrir(tester, repo);
      final consultas = repo.paginasPedidas.length;

      await tocar(tester, botonFechas());
      await tocar(tester, botonFechas());

      expect(repo.paginasPedidas.length, consultas);
    });

    testWidgets(
      'el calendario se abre dentro de la tarjeta, sin otra pantalla',
      (tester) async {
        final repo = _RepoFalso();
        await _abrir(tester, repo);
        final hoy = DateTime.now();
        final dia = DateTime(hoy.year, hoy.month, 1);

        await tocar(tester, botonFechas());
        await tocar(tester, campo('Desde'));

        expect(find.byType(CalendarDatePicker), findsOneWidget);
        expect(find.byType(HistorialEntregasPage), findsOneWidget);

        await tocar(tester, diaDelCalendario(1));

        expect(find.byType(CalendarDatePicker), findsNothing);
        expect(repo.desdes.last, dia);
        expect(
          repo.hastas.last,
          isNull,
          reason: 'falta elegir el segundo extremo',
        );
        // El "Hasta" sigue a la vista para completar el periodo.
        expect(campo('Hasta'), findsOneWidget);
      },
    );

    testWidgets(
      'elegir desde y hasta manda el rango inclusivo y vuelve a la página 1',
      (tester) async {
        final repo = _RepoFalso();
        await _abrir(tester, repo);
        final hoy = DateTime.now();
        final desde = DateTime(hoy.year, hoy.month, 1);
        final hastaDia = hoy.day >= 2 ? 2 : 1;
        final hasta = DateTime(hoy.year, hoy.month, hastaDia);

        await tocar(tester, find.text('Siguiente'));

        await tocar(tester, botonFechas());
        await tocar(tester, campo('Desde'));
        await tocar(tester, diaDelCalendario(1));

        await tocar(tester, campo('Hasta'));
        await tocar(tester, diaDelCalendario(hastaDia));

        expect(repo.desdes.last, desde);
        expect(repo.hastas.last, hasta);
        expect(repo.paginasPedidas.last, 1);
        final etiquetaDesde = formato(desde);
        final etiquetaHasta = formato(hasta);
        if (etiquetaDesde == etiquetaHasta) {
          expect(campo(etiquetaDesde), findsNWidgets(2));
        } else {
          expect(campo(etiquetaDesde), findsOneWidget);
          expect(campo(etiquetaHasta), findsOneWidget);
        }
      },
    );

    group('fecha exacta', () {
      testWidgets(
        'elegir una fecha filtra solo ese día y muestra un solo campo',
        (tester) async {
          final repo = _RepoFalso();
          await _abrir(tester, repo);
          final hoy = DateTime.now();
          final dia = DateTime(hoy.year, hoy.month, 1);

          await tocar(tester, find.text('Siguiente'));
          await tocar(tester, botonFechas());
          await tocar(tester, find.text('Fecha exacta'));

          expect(campo('Fecha'), findsOneWidget);
          expect(campo('Desde'), findsNothing);
          expect(campo('Hasta'), findsNothing);

          await tocar(tester, campo('Fecha'));
          await tocar(tester, diaDelCalendario(1));

          // Un día exacto es un rango de un solo día: desde y hasta iguales.
          expect(repo.desdes.last, dia);
          expect(repo.hastas.last, dia);
          expect(repo.paginasPedidas.last, 1);
          expect(campo(formato(dia)), findsOneWidget);
          expect(find.byType(CalendarDatePicker), findsNothing);
        },
      );

      testWidgets(
        'una fecha exacta del 20/10/2026 trae solo las entregas de ese día',
        (tester) async {
          final repo = _RepoFalso();
          final (c, _) = await _abrir(tester, repo);

          // Todas las entregas falsas son del 20/10/2026.
          await c
              .read(historialEntregasProvider.notifier)
              .filtrarPorFechas(
                DateTime(2026, 10, 20),
                hasta: DateTime(2026, 10, 20),
              );
          await tester.pumpAndSettle();
          expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);

          await c
              .read(historialEntregasProvider.notifier)
              .filtrarPorFechas(
                DateTime(2026, 10, 21),
                hasta: DateTime(2026, 10, 21),
              );
          await tester.pumpAndSettle();
          expect(
            find.text('No hay entregas en el rango de fechas seleccionado.'),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'con un filtro de un solo día, la sección abre en fecha exacta',
        (tester) async {
          final (c, _) = await _abrir(tester, _RepoFalso());
          await c
              .read(historialEntregasProvider.notifier)
              .filtrarPorFechas(
                DateTime(2026, 11, 20),
                hasta: DateTime(2026, 11, 20),
              );
          await tester.pumpAndSettle();

          await tocar(tester, botonFechas());

          expect(campo('20/11/2026'), findsOneWidget);
          expect(campo('Desde'), findsNothing);
          expect(campo('Hasta'), findsNothing);
        },
      );

      testWidgets(
        'pasar de un periodo de varios días a fecha exacta quita el filtro',
        (tester) async {
          final repo = _RepoFalso();
          final (c, _) = await _abrir(tester, repo);
          await c
              .read(historialEntregasProvider.notifier)
              .filtrarPorFechas(
                DateTime(2026, 10, 1),
                hasta: DateTime(2026, 10, 31),
              );
          await tester.pumpAndSettle();
          await tocar(tester, botonFechas());

          await tocar(tester, find.text('Fecha exacta'));

          expect(repo.desdes.last, isNull);
          expect(repo.hastas.last, isNull);
          expect(campo('Fecha'), findsOneWidget);
          expect(bordeFechas(tester), isNot(Colores.primario));
        },
      );

      testWidgets(
        'pasar de fecha exacta a periodo conserva el día en Desde y Hasta',
        (tester) async {
          final repo = _RepoFalso();
          final (c, _) = await _abrir(tester, repo);
          await c
              .read(historialEntregasProvider.notifier)
              .filtrarPorFechas(
                DateTime(2026, 11, 20),
                hasta: DateTime(2026, 11, 20),
              );
          await tester.pumpAndSettle();
          await tocar(tester, botonFechas());

          await tocar(tester, find.text('Periodo'));

          expect(campo('20/11/2026'), findsNWidgets(2));
          expect(repo.desdes.last, DateTime(2026, 11, 20));
          expect(repo.hastas.last, DateTime(2026, 11, 20));
        },
      );
    });

    testWidgets('quitar el filtro de fecha vuelve al historial completo', (
      tester,
    ) async {
      final repo = _RepoFalso();
      final (c, _) = await _abrir(tester, repo);
      await c
          .read(historialEntregasProvider.notifier)
          .filtrarPorFechas(
            DateTime(2026, 11, 10),
            hasta: DateTime(2026, 11, 20),
          );
      await tester.pumpAndSettle();
      await tocar(tester, botonFechas());

      await tocar(tester, find.byTooltip('Quitar filtro de fecha'));

      expect(repo.desdes.last, isNull);
      expect(repo.hastas.last, isNull);
      expect(repo.paginasPedidas.last, 1);
      expect(find.byTooltip('Quitar filtro de fecha'), findsNothing);
      expect(botonFechas(), findsOneWidget);
      // La sección sigue abierta para elegir otras fechas.
      expect(campo('Desde'), findsOneWidget);
      expect(campo('Hasta'), findsOneWidget);
    });

    testWidgets('la paginación conserva el rango de fechas', (tester) async {
      final repo = _RepoFalso();
      final (c, _) = await _abrir(tester, repo);
      await c
          .read(historialEntregasProvider.notifier)
          .filtrarPorFechas(
            DateTime(2026, 10, 1),
            hasta: DateTime(2026, 10, 31),
          );
      await tester.pumpAndSettle();

      await tocar(tester, find.text('Siguiente'));

      expect(repo.desdes.last, DateTime(2026, 10, 1));
      expect(repo.hastas.last, DateTime(2026, 10, 31));
      expect(repo.paginasPedidas, [1, 1, 2]);
    });

    testWidgets(
      'un rango sin entregas muestra el mensaje de fecha, no el de búsqueda',
      (tester) async {
        final repo = _RepoFalso();
        final (c, _) = await _abrir(tester, repo);
        await c
            .read(historialEntregasProvider.notifier)
            .filtrarPorFechas(
              DateTime(2026, 11, 1),
              hasta: DateTime(2026, 11, 30),
            );
        await tester.pumpAndSettle();

        expect(
          find.text('No hay entregas en el rango de fechas seleccionado.'),
          findsOneWidget,
        );
        expect(
          find.text('No hay boletas que coincidan con la búsqueda'),
          findsNothing,
        );
      },
    );

    testWidgets('un rango invertido se normaliza antes de consultar', (
      tester,
    ) async {
      final repo = _RepoFalso();
      final (c, _) = await _abrir(tester, repo);
      await c
          .read(historialEntregasProvider.notifier)
          .filtrarPorFechas(
            DateTime(2026, 10, 31),
            hasta: DateTime(2026, 10, 1),
          );
      await tester.pumpAndSettle();

      expect(repo.desdes.last, DateTime(2026, 10, 1));
      expect(repo.hastas.last, DateTime(2026, 10, 31));
      expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);
    });

    testWidgets(
      'cambiar de Desde a Hasta reconstruye el calendario con la otra fecha',
      (tester) async {
        final repo = _RepoFalso();
        final (c, _) = await _abrir(tester, repo);
        await c
            .read(historialEntregasProvider.notifier)
            .filtrarPorFechas(
              DateTime(2026, 10, 10),
              hasta: DateTime(2026, 11, 20),
            );
        await tester.pumpAndSettle();

        await tocar(tester, botonFechas());
        await tocar(tester, campo('10/10/2026'));
        expect(find.text('October 2026'), findsOneWidget);

        await tocar(tester, campo('20/11/2026'));
        expect(find.text('November 2026'), findsOneWidget);
        expect(find.text('October 2026'), findsNothing);
      },
    );

    testWidgets('elegir solo hasta deja el inicio del rango abierto', (
      tester,
    ) async {
      final repo = _RepoFalso();
      final (c, _) = await _abrir(tester, repo);
      await c
          .read(historialEntregasProvider.notifier)
          .filtrarPorFechas(null, hasta: DateTime(2026, 11, 20));
      await tester.pumpAndSettle();
      await tocar(tester, botonFechas());

      expect(repo.desdes.last, isNull);
      expect(repo.hastas.last, DateTime(2026, 11, 20));
      expect(campo('Desde'), findsOneWidget);
      expect(campo('20/11/2026'), findsOneWidget);
      expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);
    });
  });

  group('Exportar Excel (AI-79)', () {
    Finder botonExportar() =>
        find.widgetWithText(OutlinedButton, 'Exportar Excel');

    testWidgets(
      'exporta con la búsqueda y las fechas activas y avisa dónde quedó el archivo',
      (tester) async {
        final repo = _RepoFalso();
        final guardador = _GuardadorFalso();
        final (c, _) = await _abrir(tester, repo, guardador: guardador);
        final historial = c.read(historialEntregasProvider.notifier);
        await historial.buscar('solicitante 1');
        await historial.filtrarPorFechas(
          DateTime(2026, 11, 3),
          hasta: DateTime(2026, 11, 24),
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(botonExportar());
        await tester.tap(botonExportar());
        await tester.pumpAndSettle();

        expect(repo.exportaciones.single, (
          consulta: 'solicitante 1',
          desde: DateTime(2026, 11, 3),
          hasta: DateTime(2026, 11, 24),
        ));
        expect(guardador.nombres, ['historial-entregas-2026-11-25.xlsx']);
        expect(
          find.text(
            'Se guardó historial-entregas-2026-11-25.xlsx en Descargas.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'mientras exporta el botón se desactiva y muestra un indicador',
      (tester) async {
        final repo = _RepoFalso()..exportarPendiente = Completer<void>();
        await _abrir(tester, repo);

        await tester.ensureVisible(botonExportar());
        await tester.tap(botonExportar());
        await tester.pump();

        expect(
          tester.widget<OutlinedButton>(botonExportar()).onPressed,
          isNull,
        );
        expect(
          find.descendant(
            of: botonExportar(),
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );
        await tester.tap(botonExportar(), warnIfMissed: false);
        expect(
          repo.exportaciones,
          hasLength(1),
          reason: 'un segundo toque no inicia otra descarga',
        );

        repo.exportarPendiente!.complete();
        await tester.pumpAndSettle();
        expect(
          tester.widget<OutlinedButton>(botonExportar()).onPressed,
          isNotNull,
        );
      },
    );

    testWidgets('avisa si el archivo trae solo las primeras 1000 entregas', (
      tester,
    ) async {
      final repo = _RepoFalso()..totalExportado = 1500;
      await _abrir(tester, repo);

      await tester.ensureVisible(botonExportar());
      await tester.tap(botonExportar());
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Trae solo las primeras 1000 de 1500 entregas'),
        findsOneWidget,
      );
    });

    testWidgets(
      'si falla muestra el mensaje del servidor y se puede volver a intentar',
      (tester) async {
        final repo = _RepoFalso()
          ..errorExportar = const ErrorNegocio(
            'SIN_CONEXION',
            'No hay conexión con el servidor.',
          );
        await _abrir(tester, repo);

        await tester.ensureVisible(botonExportar());
        await tester.tap(botonExportar());
        await tester.pumpAndSettle();

        expect(find.text('No hay conexión con el servidor.'), findsOneWidget);
        expect(
          tester.widget<OutlinedButton>(botonExportar()).onPressed,
          isNotNull,
        );
      },
    );
  });

  test('mensajeExportacion explica dónde quedó y si se cortó', () {
    expect(
      mensajeExportacion(
        const ExportacionHistorial(
          nombre: 'historial.xlsx',
          carpeta: 'Descargas',
          total: 3,
          recortado: false,
        ),
      ),
      'Se guardó historial.xlsx en Descargas.',
    );
    expect(
      mensajeExportacion(
        const ExportacionHistorial(
          nombre: 'historial.xlsx',
          carpeta: 'Descargas',
          total: 1200,
          recortado: true,
        ),
      ),
      'Se guardó historial.xlsx en Descargas. Trae solo las primeras 1000 de 1200 entregas; '
      'usa la búsqueda o las fechas para exportar el resto.',
    );
  });

  test('el controlador pide 9 filas por página, como el Figma', () {
    expect(HistorialEntregasControlador.porPagina, 9);
  });

  // AI-76: al salir del historial (por ejemplo, al cerrar sesión) y volver a entrar,
  // la pantalla se crea con la búsqueda y las fechas vacías. La tabla tiene que
  // coincidir: página 1 y sin filtros, no la página y los filtros de antes.
  group('al volver a entrar al historial', () {
    Future<void> salirYVolver(WidgetTester tester, GoRouter router) async {
      router.go(
        rutaNuevaEntrega,
      ); // reemplaza el historial: la pantalla se desmonta
      await tester.pumpAndSettle();
      expect(find.byType(HistorialEntregasPage), findsNothing);
      router.go(rutaHistorialEntregas);
      await tester.pumpAndSettle();
    }

    testWidgets('la paginación vuelve a la página 1', (tester) async {
      final repo = _RepoFalso();
      final (_, router) = await _abrir(tester, repo);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(repo.paginasPedidas.last, 2);

      await salirYVolver(tester, router);

      expect(repo.paginasPedidas.last, 1);
      expect(
        find.text('ENT-2026-0020'),
        findsOneWidget,
        reason: 'primera fila de la página 1',
      );
    });

    testWidgets(
      'la búsqueda y las fechas no quedan aplicadas con los campos vacíos',
      (tester) async {
        final repo = _RepoFalso();
        final (c, router) = await _abrir(tester, repo);
        await tester.enterText(
          find.widgetWithText(TextField, 'Buscar por solicitante o folio'),
          'solicitante 1',
        );
        await tester.pump(HistorialEntregasPage.esperaBusqueda);
        await c
            .read(historialEntregasProvider.notifier)
            .filtrarPorFechas(
              DateTime(2026, 10, 1),
              hasta: DateTime(2026, 10, 31),
            );
        await tester.pumpAndSettle();

        await salirYVolver(tester, router);

        expect(repo.consultas.last, '');
        expect(repo.desdes.last, isNull);
        expect(repo.hastas.last, isNull);
        expect(find.text('Mostrando 9 de 20 registros'), findsOneWidget);
      },
    );

    testWidgets('abrir "+ Nueva entrega" y regresar conserva la página', (
      tester,
    ) async {
      final repo = _RepoFalso();
      final (_, router) = await _abrir(tester, repo);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      // push deja el historial debajo: al regresar sigue donde estaba.
      router.push(rutaNuevaEntrega);
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();

      expect(repo.paginasPedidas.last, 2);
      expect(
        find.text('ENT-2026-0011'),
        findsOneWidget,
        reason: 'primera fila de la página 2',
      );
    });
  });
}
