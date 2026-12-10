import 'dart:async';

import 'package:almacen_itson/app.dart';
import 'package:almacen_itson/arranque.dart';
import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/tema/tema.dart';
import 'package:almacen_itson/features/alertas/datos/notificaciones_repositorio.dart';
import 'package:almacen_itson/features/alertas/presentacion/notificaciones_controlador.dart';
import 'package:almacen_itson/features/autenticacion/datos/almacen_sesion.dart';
import 'package:almacen_itson/features/autenticacion/presentacion/sesion_controlador.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/datos/robo_extravio.dart';
import 'package:almacen_itson/features/prestamos/presentacion/panel_prestamos_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/reportar_robo_extravio_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/etiqueta_seguimiento.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/prestamo_detalle_modal.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/reportar_robo_extravio_dialogo.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../alertas/presentacion/campana_avisos_test.dart' as avisos;
import 'prestamos_falsos.dart';

// Préstamo del 17/10/2026 08:57 a.m. (Hermosillo, 15:57 UTC), vencido.
const _prestamo = PrestamoDetalle(
  id: 1,
  folio: 'PRE-2026-0001',
  campusId: 1,
  estado: 'ACTIVO',
  seguimiento: SeguimientoPrestamo.vencido,
  cumplimiento: 'VENCIDO',
  diasRetraso: 2,
  activo: PrestamoDetalleActivo(
    id: 9,
    codigo: '912391',
    nombre: 'Rotomartillo',
    modelo: 'DCF887D2',
    numeroSerie: '2023351982',
  ),
  solicitante: PrestamoSolicitante(trabajadorId: 15, nombre: 'Mario Acosta'),
  prestadoEn: '2026-10-17T15:57:00.000Z',
  fechaPrevista: '2026-10-18T15:57:00.000Z',
  diasPrestamo: 1,
);

Future<ProviderContainer> _abrir(
  WidgetTester tester,
  PrestamosRepoFalso repo,
) async {
  tester.view.physicalSize = const Size(1200, 3300);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);

  final c = ProviderContainer(
    retry: reintentoProveedores,
    overrides: [
      proveedorPrestamosRepositorio.overrideWithValue(repo),
      // 19/10/2026 08:00 a.m. en Hermosillo.
      relojProvider.overrideWithValue(() => DateTime.utc(2026, 10, 19, 15)),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        locale: idiomaApp,
        supportedLocales: const [idiomaApp],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () =>
                    mostrarReportarRoboExtravio(context, prestamo: _prestamo),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Abrir'));
  await tester.pumpAndSettle();
  return c;
}

ReportarRoboExtravioControlador _control(ProviderContainer c) =>
    c.read(reportarRoboExtravioProvider.notifier);

FilledButton _botonRegistrar(WidgetTester tester) =>
    tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Registrar robo / extravío'),
    );

Future<void> _confirmarCasilla(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const ValueKey('confirmarRobo')));
  await tester.tap(find.byKey(const ValueKey('confirmarRobo')));
  await tester.pump();
}

Future<void> _registrar(WidgetTester tester) async {
  await tester.pump();
  final boton = find.widgetWithText(FilledButton, 'Registrar robo / extravío');
  await tester.ensureVisible(boton);
  await tester.tap(boton);
  await tester.pumpAndSettle();
}

/// Llena el formulario completo con un robo del 18/10 en el estacionamiento.
Future<void> _llenar(WidgetTester tester, ProviderContainer c) async {
  await tester.tap(find.text('Robo'));
  _control(c).setFecha(DateTime(2026, 10, 18));
  await tester.enterText(
    find.byKey(const ValueKey('lugarIncidente')),
    'Estacionamiento norte',
  );
  await tester.enterText(
    find.byKey(const ValueKey('descripcionIncidente')),
    'Lo sacaron del carro.',
  );
  await tester.pump();
}

void main() {
  testWidgets(
    'muestra la información general, los datos del incidente y el aviso',
    (tester) async {
      await _abrir(tester, PrestamosRepoFalso());

      expect(find.text('Registrar robo / extravío'), findsWidgets);
      expect(find.text('Información general'), findsOneWidget);
      for (final dato in [
        '912391',
        'Rotomartillo',
        'DCF887D2',
        '2023351982',
        'Mario Acosta',
        '08:57 a.m. 17/10/2026',
      ]) {
        expect(find.text(dato), findsOneWidget, reason: dato);
      }
      expect(find.text('Datos del incidente'), findsOneWidget);
      expect(find.text('Robo'), findsOneWidget);
      expect(find.text('Extravío'), findsOneWidget);
      expect(find.text('dd/mm/aaaa'), findsOneWidget);
      expect(find.text('hh:mm'), findsOneWidget);
      expect(
        find.text('Indica dónde ocurrió el robo o extravío'),
        findsOneWidget,
      );
      expect(
        find.text('Describe lo ocurrido y las circunstancias del incidente'),
        findsOneWidget,
      );
      expect(find.text('Antes de confirmar'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
    },
  );

  testWidgets('confirmación: el botón se habilita hasta marcar la casilla', (
    tester,
  ) async {
    final repo = PrestamosRepoFalso();
    final c = await _abrir(tester, repo);
    await _llenar(tester, c);

    expect(_botonRegistrar(tester).onPressed, isNull);

    await _confirmarCasilla(tester);
    expect(_botonRegistrar(tester).onPressed, isNotNull);

    // Desmarcarla lo vuelve a deshabilitar.
    await _confirmarCasilla(tester);
    expect(_botonRegistrar(tester).onPressed, isNull);
    expect(repo.reportesRobo, isEmpty);
  });

  testWidgets('el tipo, la fecha, el lugar y la descripción son obligatorios', (
    tester,
  ) async {
    final repo = PrestamosRepoFalso();
    await _abrir(tester, repo);
    await _confirmarCasilla(tester);

    await _registrar(tester);

    expect(find.text(mensajeFaltaTipo), findsOneWidget);
    expect(find.text(mensajeFaltaFecha), findsOneWidget);
    expect(find.text(mensajeFaltaLugar), findsOneWidget);
    expect(find.text(mensajeFaltaDescripcion), findsOneWidget);
    expect(repo.reportesRobo, isEmpty);
  });

  testWidgets('una descripción de solo espacios no cuenta', (tester) async {
    final repo = PrestamosRepoFalso();
    final c = await _abrir(tester, repo);
    await _llenar(tester, c);
    await tester.enterText(
      find.byKey(const ValueKey('descripcionIncidente')),
      '   ',
    );
    await _confirmarCasilla(tester);

    await _registrar(tester);

    expect(find.text(mensajeFaltaDescripcion), findsOneWidget);
    expect(repo.reportesRobo, isEmpty);
  });

  testWidgets(
    'manda la declaración con tipo, fecha, lugar y descripción y muestra el folio ROB-',
    (tester) async {
      final repo = PrestamosRepoFalso();
      final c = await _abrir(tester, repo);
      await _llenar(tester, c);
      await _confirmarCasilla(tester);

      await _registrar(tester);

      // Cada dato del incidente va en su campo; la declaración es la descripción.
      expect(repo.reportesRobo.single.prestamoId, 1);
      expect(repo.reportesRobo.single.cuerpo, {
        'declaracion': 'Lo sacaron del carro.',
        'tipo': 'ROBO',
        'fechaIncidente': '2026-10-18',
        'lugar': 'Estacionamiento norte',
      });
      expect(find.text('Robo / extravío registrado'), findsOneWidget);
      expect(find.text('ROB-2026-0001'), findsOneWidget);
      expect(find.text('912391 · Rotomartillo'), findsOneWidget);
      final estado = tester.widget<PildoraEstado>(
        find.widgetWithText(PildoraEstado, 'Robo / extravío'),
      );
      expect(estado.fondo, Colores.encabezadoTabla);

      await tester.tap(find.text('Volver a préstamos'));
      await tester.pumpAndSettle();
      expect(find.text('Robo / extravío registrado'), findsNothing);
    },
  );

  testWidgets('la hora es opcional y, si se captura, se manda', (tester) async {
    final repo = PrestamosRepoFalso();
    final c = await _abrir(tester, repo);
    await _llenar(tester, c);
    _control(c).setHora(14, 30);
    await tester.pump();
    expect(find.text('02:30 p.m.'), findsOneWidget);
    await _confirmarCasilla(tester);

    await _registrar(tester);

    expect(repo.reportesRobo.single.cuerpo['horaIncidente'], '14:30');
  });

  testWidgets('la fecha se elige con el calendario', (tester) async {
    final c = await _abrir(tester, PrestamosRepoFalso());

    await tester.tap(find.byKey(const ValueKey('fechaIncidente')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('18'));
    await tester.tap(find.text('ACEPTAR'));
    await tester.pumpAndSettle();

    expect(_control(c).state.fecha, DateTime(2026, 10, 18));
    expect(find.text('18/10/2026'), findsOneWidget);
  });

  testWidgets('el calendario y el reloj están en español', (tester) async {
    await _abrir(tester, PrestamosRepoFalso());

    await tester.tap(find.byKey(const ValueKey('fechaIncidente')));
    await tester.pumpAndSettle();
    expect(find.text('octubre de 2026'), findsOneWidget);
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('horaIncidente')));
    await tester.pumpAndSettle();
    // El reloj de 12 horas, como se muestran las horas en la app.
    expect(find.text('a.m.'), findsOneWidget);
    expect(find.text('p.m.'), findsOneWidget);
  });

  testWidgets('no permite una fecha futura ni anterior al préstamo', (
    tester,
  ) async {
    final repo = PrestamosRepoFalso();
    final c = await _abrir(tester, repo);
    await _llenar(tester, c);
    await _confirmarCasilla(tester);

    _control(c).setFecha(DateTime(2026, 10, 25));
    await _registrar(tester);
    expect(find.text(mensajeFechaFuturaIncidente), findsOneWidget);

    _control(c).setFecha(DateTime(2026, 10, 10));
    await _registrar(tester);
    expect(find.text(mensajeFechaAntesDelPrestamoIncidente), findsOneWidget);
    expect(repo.reportesRobo, isEmpty);
  });

  testWidgets('cuenta los caracteres que quedan de la descripción (255)', (
    tester,
  ) async {
    final c = await _abrir(tester, PrestamosRepoFalso());
    await _llenar(tester, c);

    expect(
      find.text(
        'Quedan ${largoMaximoDeclaracion - 'Lo sacaron del carro.'.length} caracteres',
      ),
      findsOneWidget,
    );

    // No deja escribir más de 255.
    await tester.enterText(
      find.byKey(const ValueKey('descripcionIncidente')),
      'x' * 300,
    );
    await tester.pump();
    expect(_control(c).state.descripcion.length, largoMaximoDeclaracion);
    expect(find.text('Quedan 0 caracteres'), findsOneWidget);
  });

  testWidgets('un error del servidor se muestra y se puede reintentar', (
    tester,
  ) async {
    final repo = PrestamosRepoFalso()
      ..errorRobo = const ErrorNegocio(
        'PRESTAMO_CERRADO',
        'El préstamo ya está cerrado (devuelto).',
      );
    final c = await _abrir(tester, repo);
    await _llenar(tester, c);
    await _confirmarCasilla(tester);

    await _registrar(tester);
    expect(
      find.text('El préstamo ya está cerrado (devuelto).'),
      findsOneWidget,
    );
    expect(find.text('Robo / extravío registrado'), findsNothing);

    repo.errorRobo = null;
    await _registrar(tester);
    expect(find.text('ROB-2026-0001'), findsOneWidget);
    expect(repo.reportesRobo, hasLength(2));
  });

  testWidgets('"Cancelar" cierra sin reportar nada', (tester) async {
    final repo = PrestamosRepoFalso();
    await _abrir(tester, repo);

    await tester.ensureVisible(find.text('Cancelar'));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    expect(find.text('Datos del incidente'), findsNothing);
    expect(repo.reportesRobo, isEmpty);
  });

  group('fechas en hora de Hermosillo, no del dispositivo', () {
    // Reloj: 20/10/2026 03:00 UTC = 19/10/2026 08:00 p.m. en Hermosillo.
    // Préstamo: 18/10/2026 06:30 UTC = 17/10/2026 11:30 p.m. en Hermosillo.
    const prestamoNocturno = PrestamoDetalle(
      id: 2,
      folio: 'PRE-2026-0002',
      campusId: 1,
      estado: 'ACTIVO',
      seguimiento: SeguimientoPrestamo.vencido,
      cumplimiento: 'VENCIDO',
      activo: PrestamoDetalleActivo(
        id: 9,
        codigo: '912391',
        nombre: 'Rotomartillo',
        modelo: 'DCF887D2',
        numeroSerie: '2023351982',
      ),
      solicitante: PrestamoSolicitante(
        trabajadorId: 15,
        nombre: 'Mario Acosta',
      ),
      prestadoEn: '2026-10-18T06:30:00.000Z',
      fechaPrevista: '2026-10-19T06:30:00.000Z',
      diasPrestamo: 1,
    );

    ProviderContainer crear() {
      final c = ProviderContainer(
        overrides: [
          proveedorPrestamosRepositorio.overrideWithValue(PrestamosRepoFalso()),
          relojProvider.overrideWithValue(() => DateTime.utc(2026, 10, 20, 3)),
        ],
      );
      addTearDown(c.dispose);
      c.listen(reportarRoboExtravioProvider, (_, _) {});
      return c;
    }

    String? errorCon(ProviderContainer c, DateTime dia, {int? hora}) {
      _control(c)
        ..setFecha(dia)
        ..setHora(hora, hora == null ? null : 0)
        ..elegirTipo(TipoIncidente.robo)
        ..setLugar('Taller')
        ..setDescripcion('Se perdió.')
        ..setConfirmado(true);
      // Marca el intento de envío sin mandar nada (la fecha se valida primero).
      c.read(reportarRoboExtravioProvider.notifier).state = c
          .read(reportarRoboExtravioProvider)
          .copyWith(intentoEnviar: true);
      return _control(c).errorFecha(prestamoNocturno);
    }

    test('"hoy" es el día de Hermosillo aunque en UTC ya sea mañana', () {
      final c = crear();
      expect(errorCon(c, DateTime(2026, 10, 19)), isNull);
      expect(errorCon(c, DateTime(2026, 10, 20)), mensajeFechaFuturaIncidente);
    });

    test('la hora futura se compara con la hora de Hermosillo', () {
      final c = crear();
      expect(errorCon(c, DateTime(2026, 10, 19), hora: 19), isNull);
      expect(
        errorCon(c, DateTime(2026, 10, 19), hora: 21),
        mensajeFechaFuturaIncidente,
      );
    });

    test('el día real del préstamo (11:30 p.m. en Hermosillo) se acepta', () {
      final c = crear();
      expect(errorCon(c, DateTime(2026, 10, 17)), isNull);
      expect(
        errorCon(c, DateTime(2026, 10, 16)),
        mensajeFechaAntesDelPrestamoIncidente,
      );
    });
  });

  test('si el diálogo se cierra mientras se envía, no falla y sí recarga las listas', () async {
    final repo = PrestamosRepoFalso()..roboPendiente = Completer<void>();
    final c = ProviderContainer(
      overrides: [proveedorPrestamosRepositorio.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    final sub = c.listen(reportarRoboExtravioProvider, (_, _) {});
    c.listen(panelPrestamosProvider, (_, _) {});
    await c.read(panelPrestamosProvider.future);
    final antes = repo.panelPedidos.length;

    final control = _control(c)
      ..elegirTipo(TipoIncidente.robo)
      ..setFecha(DateTime(2026, 10, 18))
      ..setLugar('Taller')
      ..setDescripcion('Se perdió.')
      ..setConfirmado(true);
    final envio = control.registrar(_prestamo);

    // Se cierra el diálogo: nadie escucha y el controlador se descarta.
    sub.close();
    await Future<void>.delayed(Duration.zero);
    repo.roboPendiente!.complete();

    expect(await envio, isTrue);
    await c.read(panelPrestamosProvider.future);
    expect(repo.panelPedidos.length, greaterThan(antes));
  });

  test('al registrar se actualiza la campana', () async {
    final repoAvisos = avisos.RepositorioAvisosFalso([avisos.aviso(1)]);
    final c = ProviderContainer(
      overrides: [
        proveedorAlmacenSesion.overrideWithValue(
          AlmacenSesionMemoria(avisos.sesion()),
        ),
        proveedorNotificacionesRepositorio.overrideWithValue(repoAvisos),
        proveedorPrestamosRepositorio.overrideWithValue(PrestamosRepoFalso()),
      ],
    );
    addTearDown(c.dispose);
    c.listen(reportarRoboExtravioProvider, (_, _) {});
    c.listen(notificacionesProvider, (_, _) {});
    await c.read(controladorSesionProvider.future);
    expect((await c.read(notificacionesProvider.future)).noLeidas, 1);

    // El servidor ya no manda el aviso de un préstamo cerrado.
    repoAvisos.avisos = [];
    final control = _control(c)
      ..elegirTipo(TipoIncidente.extravio)
      ..setFecha(DateTime(2026, 10, 18))
      ..setLugar('Taller')
      ..setDescripcion('No se encontró.')
      ..setConfirmado(true);
    expect(await control.registrar(_prestamo), isTrue);

    expect((await c.read(notificacionesProvider.future)).noLeidas, 0);
  });

  testWidgets('mientras se envía, "atrás" no cierra el diálogo', (
    tester,
  ) async {
    final repo = PrestamosRepoFalso()..roboPendiente = Completer<void>();
    final c = await _abrir(tester, repo);
    await _llenar(tester, c);
    await _confirmarCasilla(tester);

    await tester.pump();
    final boton = find.widgetWithText(
      FilledButton,
      'Registrar robo / extravío',
    );
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pump();
    expect(_control(c).state.enviando, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Datos del incidente'), findsOneWidget);

    repo.roboPendiente!.complete();
    await tester.pumpAndSettle();
    expect(find.text('ROB-2026-0001'), findsOneWidget);
  });

  test('al registrar se recargan los préstamos activos', () async {
    final repo = PrestamosRepoFalso();
    final c = ProviderContainer(
      overrides: [proveedorPrestamosRepositorio.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    c.listen(reportarRoboExtravioProvider, (_, _) {});
    c.listen(panelPrestamosProvider, (_, _) {});
    await c.read(panelPrestamosProvider.future);
    final antes = repo.panelPedidos.length;

    _control(c)
      ..elegirTipo(TipoIncidente.extravio)
      ..setFecha(DateTime(2026, 10, 18))
      ..setLugar('Taller')
      ..setDescripcion('No se encontró.')
      ..setConfirmado(true);
    final ok = await _control(c).registrar(_prestamo);
    await c.read(panelPrestamosProvider.future);

    expect(ok, isTrue);
    expect(repo.panelPedidos.length, greaterThan(antes));
  });

  testWidgets('"Robo / Extravío" del detalle abre este formulario', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3300);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      retry: reintentoProveedores,
      overrides: [
        proveedorPrestamosRepositorio.overrideWithValue(PrestamosRepoFalso()),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showPrestamoDetalleModalPorId(context, id: 20),
                child: const Text('Ver detalle'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ver detalle'));
    await tester.pumpAndSettle();

    final robo = find.widgetWithText(TextButton, 'Robo / Extravío');
    await tester.ensureVisible(robo);
    await tester.tap(robo);
    await tester.pumpAndSettle();

    expect(find.text('Detalle del préstamo'), findsNothing);
    expect(find.text('Datos del incidente'), findsOneWidget);
    expect(find.text('ACT-020'), findsOneWidget);
  });
}
