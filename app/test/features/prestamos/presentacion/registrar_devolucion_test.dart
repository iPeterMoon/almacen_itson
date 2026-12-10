import 'dart:async';
import 'dart:typed_data';

import 'package:almacen_itson/arranque.dart';
import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/tema/tema.dart';
import 'package:almacen_itson/features/alertas/datos/notificaciones_repositorio.dart';
import 'package:almacen_itson/features/alertas/presentacion/notificaciones_controlador.dart';
import 'package:almacen_itson/features/autenticacion/datos/almacen_sesion.dart';
import 'package:almacen_itson/features/autenticacion/presentacion/sesion_controlador.dart';
import 'package:almacen_itson/features/prestamos/datos/devolucion.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/presentacion/panel_prestamos_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/registrar_devolucion_controlador.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/etiqueta_seguimiento.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/prestamo_detalle_modal.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/registrar_devolucion_dialogo.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../alertas/presentacion/campana_avisos_test.dart' as avisos;
import 'prestamos_falsos.dart';

// Vencía el 20/10/2026 a las 08:57 a.m. de Hermosillo (15:57 UTC).
const _prestamo = PrestamoDetalle(
  id: 1,
  folio: 'PRE-2026-0001',
  campusId: 1,
  estado: 'ACTIVO',
  seguimiento: SeguimientoPrestamo.vigente,
  cumplimiento: 'VIGENTE',
  diasRestantes: 1,
  activo: PrestamoDetalleActivo(
    id: 9,
    codigo: '912391',
    nombre: 'Rotomartillo',
    modelo: 'DCF887D2',
    numeroSerie: '2023351982',
  ),
  solicitante: PrestamoSolicitante(trabajadorId: 15, nombre: 'Mario Acosta'),
  prestadoEn: '2026-10-17T15:57:00.000Z',
  fechaPrevista: '2026-10-20T15:57:00.000Z',
  diasPrestamo: 3,
);

final _png = Uint8List.fromList([1, 2, 3]);

Future<ProviderContainer> _abrir(
  WidgetTester tester,
  PrestamosRepoFalso repo,
) async {
  tester.view.physicalSize = const Size(1200, 3600);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);

  final c = ProviderContainer(
    retry: reintentoProveedores,
    overrides: [
      proveedorPrestamosRepositorio.overrideWithValue(repo),
      almacenistaActualProvider.overrideWithValue('Pedro Luna Olivarría'),
      // 19/10/2026 08:00 a.m. en Hermosillo.
      relojProvider.overrideWithValue(() => DateTime.utc(2026, 10, 19, 15)),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () =>
                    mostrarRegistrarDevolucion(context, prestamo: _prestamo),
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

RegistrarDevolucionControlador _control(ProviderContainer c) =>
    c.read(registrarDevolucionProvider.notifier);

void _firmarAmbos(ProviderContainer c) => _control(c)
  ..setFirmaEntrega(_png)
  ..setFirmaRecibe(_png);

Future<void> _confirmar(WidgetTester tester) async {
  // Antes se dibuja el cuadro: con las firmas recién puestas el botón se habilita.
  await tester.pump();
  final boton = find.widgetWithText(FilledButton, 'Confirmar devolución');
  await tester.ensureVisible(boton);
  await tester.tap(boton);
  await tester.pumpAndSettle();
}

FilledButton _botonConfirmar(WidgetTester tester) =>
    tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirmar devolución'),
    );

void main() {
  group('formulario (AI-102)', () {
    testWidgets('muestra la información general, el dictamen y las firmas', (
      tester,
    ) async {
      await _abrir(tester, PrestamosRepoFalso());

      expect(find.text('Registrar devolución'), findsOneWidget);
      expect(find.text('Información general'), findsOneWidget);
      expect(find.text('912391'), findsOneWidget);
      expect(find.text('Rotomartillo'), findsOneWidget);
      expect(find.text('08:57 a.m. 17/10/2026'), findsOneWidget);
      expect(find.text('Estado en que regresó el equipo'), findsOneWidget);
      // "Funcional" en lugar de "Buen estado", como en el Figma.
      expect(find.text('Funcional'), findsOneWidget);
      expect(find.text('Buen estado'), findsNothing);
      expect(find.text('Dañado'), findsOneWidget);
      // Funcional viene elegido; la descripción solo aparece si está dañado.
      expect(
        tester.getSemantics(find.bySemanticsLabel('Funcional')),
        isSemantics(isSelected: true),
      );
      expect(find.text('Descripción del daño *'), findsNothing);
      expect(find.text('Observaciones (opcional)'), findsOneWidget);
      // Fecha y hora de devolución: la actual (reloj de la prueba: 19/10 08:00 a.m.).
      expect(find.text('Fecha y hora de devolución'), findsOneWidget);
      expect(find.text('08:00 a.m. 19/10/2026'), findsOneWidget);
      expect(find.text('Entregado por:'), findsOneWidget);
      expect(find.text('Mario Acosta'), findsWidgets);
      expect(find.text('Recibido por:'), findsOneWidget);
      expect(find.text('Pedro Luna Olivarría'), findsOneWidget);
      expect(find.text('Cancelar'), findsOneWidget);
      expect(find.text('Confirmar devolución'), findsOneWidget);
    });

    testWidgets(
      '"Confirmar devolución" se habilita hasta que están las dos firmas',
      (tester) async {
        final repo = PrestamosRepoFalso();
        final c = await _abrir(tester, repo);

        // Sin firmas: deshabilitado y con la indicación de que falta firmar.
        expect(_botonConfirmar(tester).onPressed, isNull);
        expect(
          find.text(
            'Para confirmar, firman quien entrega y quien recibe el equipo.',
          ),
          findsOneWidget,
        );

        // Con una sola firma sigue deshabilitado.
        _control(c).setFirmaEntrega(_png);
        await tester.pump();
        expect(_botonConfirmar(tester).onPressed, isNull);
        _control(c)
          ..setFirmaEntrega(null)
          ..setFirmaRecibe(_png);
        await tester.pump();
        expect(_botonConfirmar(tester).onPressed, isNull);

        // Con las dos se habilita y desaparece la indicación.
        _control(c).setFirmaEntrega(_png);
        await tester.pump();
        expect(_botonConfirmar(tester).onPressed, isNotNull);
        expect(
          find.text(
            'Para confirmar, firman quien entrega y quien recibe el equipo.',
          ),
          findsNothing,
        );

        // "Limpiar firma" la quita y se vuelve a deshabilitar.
        await tester.ensureVisible(find.text('Limpiar firma').first);
        await tester.tap(find.text('Limpiar firma').first);
        await tester.pump();
        expect(_botonConfirmar(tester).onPressed, isNull);
        expect(repo.devoluciones, isEmpty);
      },
    );

    testWidgets('si está dañado, la descripción del defecto es obligatoria', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso();
      final c = await _abrir(tester, repo);
      _firmarAmbos(c);

      await tester.tap(find.text('Dañado'));
      await tester.pumpAndSettle();
      expect(find.text('Descripción del daño *'), findsOneWidget);

      // Solo espacios no cuenta como descripción.
      await tester.enterText(
        find.byKey(const ValueKey('descripcionDano')),
        '  ',
      );
      await _confirmar(tester);

      expect(find.text(mensajeFaltaDescripcion), findsOneWidget);
      expect(repo.devoluciones, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('descripcionDano')),
        'Broca trabada',
      );
      await _confirmar(tester);

      final solicitud = repo.devoluciones.single.solicitud;
      expect(solicitud.condicion, CondicionDevolucion.danado);
      expect(solicitud.toJson()['descripcionDano'], 'Broca trabada');
    });

    testWidgets(
      'funcional: no pide descripción y manda las observaciones, sin fecha',
      (tester) async {
        final repo = PrestamosRepoFalso();
        final c = await _abrir(tester, repo);
        _firmarAmbos(c);
        await tester.enterText(
          find.byKey(const ValueKey('observaciones')),
          'Se entregó con estuche',
        );

        await _confirmar(tester);

        final envio = repo.devoluciones.single;
        expect(envio.prestamoId, 1);
        // La fecha y hora no se manda: la registra el servidor (HU9 E1).
        expect(envio.solicitud.toJson(), {
          'condicion': 'BUEN_ESTADO',
          'observaciones': 'Se entregó con estuche',
          'firmaEntrega': 'AQID',
          'firmaRecibe': 'AQID',
        });
      },
    );
  });

  group('fecha y hora de devolución (HU9 E1)', () {
    testWidgets('muestra la fecha y hora actual y no se puede cambiar', (
      tester,
    ) async {
      await _abrir(tester, PrestamosRepoFalso());

      expect(find.text('08:00 a.m. 19/10/2026'), findsOneWidget);
      expect(
        find.text('Se registra automáticamente al confirmar la devolución.'),
        findsOneWidget,
      );

      // Tocarla no abre ningún calendario ni reloj.
      await tester.tap(find.byKey(const ValueKey('fechaDevolucion')));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsNothing);
      expect(find.byType(TimePickerDialog), findsNothing);
      expect(
        find.byType(InkWell).evaluate().where((e) {
          final w = e.widget as InkWell;
          return w.key == const ValueKey('fechaDevolucion');
        }),
        isEmpty,
      );
    });

    testWidgets(
      'el resumen muestra la fecha que registró el servidor, no la de la tableta',
      (tester) async {
        // La tableta marca 08:00 a.m.; el servidor registró las 08:04 a.m.
        final repo = PrestamosRepoFalso()
          ..resultadoDevolucion = const ResultadoDevolucion(
            devolucionId: 16,
            folio: 'DEV-2026-0016',
            diasRetraso: 0,
            estadoActivo: EstadoActivoDevuelto.disponible,
            devueltoEn: '2026-10-19T15:04:00.000Z',
          );
        final c = await _abrir(tester, repo);
        _firmarAmbos(c);

        await _confirmar(tester);

        expect(find.text('Devolución registrada'), findsOneWidget);
        expect(find.text('08:04 a.m. 19/10/2026'), findsOneWidget);
        expect(find.text('08:00 a.m. 19/10/2026'), findsNothing);
      },
    );
  });

  group('envío', () {
    testWidgets('un error del servidor se muestra y se puede reintentar', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso()
        ..errorDevolucion = const ErrorNegocio(
          'PRESTAMO_CERRADO',
          'El préstamo 1 ya está cerrado (devuelto).',
        );
      final c = await _abrir(tester, repo);
      _firmarAmbos(c);

      await _confirmar(tester);

      expect(
        find.text('El préstamo 1 ya está cerrado (devuelto).'),
        findsOneWidget,
      );
      expect(find.text('Devolución registrada'), findsNothing);

      repo.errorDevolucion = null;
      await _confirmar(tester);
      expect(find.text('Devolución registrada'), findsOneWidget);
      expect(repo.devoluciones, hasLength(2));
    });

    testWidgets('"Cancelar" cierra sin registrar nada', (tester) async {
      final repo = PrestamosRepoFalso();
      await _abrir(tester, repo);

      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(find.text('Registrar devolución'), findsNothing);
      expect(repo.devoluciones, isEmpty);
    });
  });

  group('resumen (AI-104)', () {
    testWidgets(
      'a tiempo: folio, fecha y hora, "A tiempo" y el equipo Disponible',
      (tester) async {
        final c = await _abrir(tester, PrestamosRepoFalso());
        _firmarAmbos(c);

        await _confirmar(tester);

        expect(find.text('Devolución registrada'), findsOneWidget);
        expect(find.text('DEV-2026-0012'), findsOneWidget);
        expect(find.text('912391 · Rotomartillo'), findsOneWidget);
        // 2026-10-19T15:00Z en Hermosillo.
        expect(find.text('08:00 a.m. 19/10/2026'), findsOneWidget);
        expect(find.text('A tiempo'), findsOneWidget);
        expect(find.text('Disponible'), findsOneWidget);
        final estado = tester.widget<PildoraEstado>(
          find.widgetWithText(PildoraEstado, 'Disponible'),
        );
        expect(estado.fondo, Colores.exitoFondo);
      },
    );

    testWidgets('tardío y dañado: "Retraso de X días" y En reparación', (
      tester,
    ) async {
      final repo = PrestamosRepoFalso()
        ..resultadoDevolucion = const ResultadoDevolucion(
          devolucionId: 13,
          folio: 'DEV-2026-0013',
          diasRetraso: 2,
          estadoActivo: EstadoActivoDevuelto.enReparacion,
          devueltoEn: '2026-10-22T16:30:00.000Z',
        );
      final c = await _abrir(tester, repo);
      _firmarAmbos(c);

      await _confirmar(tester);

      expect(find.text('Retraso de 2 días'), findsOneWidget);
      expect(find.text('En reparación'), findsOneWidget);
      final retraso = tester.widget<PildoraEstado>(
        find.widgetWithText(PildoraEstado, 'Retraso de 2 días'),
      );
      expect(retraso.fondo, Colores.tardeFondo);
      final estado = tester.widget<PildoraEstado>(
        find.widgetWithText(PildoraEstado, 'En reparación'),
      );
      expect(estado.fondo, Colores.avisoFondo);
    });

    testWidgets('tardío el mismo día: el retraso en horas', (tester) async {
      // Vencía a las 15:57 UTC y se devolvió a las 19:10 UTC del mismo día.
      final repo = PrestamosRepoFalso()
        ..resultadoDevolucion = const ResultadoDevolucion(
          devolucionId: 14,
          folio: 'DEV-2026-0014',
          diasRetraso: 0,
          estadoActivo: EstadoActivoDevuelto.disponible,
          devueltoEn: '2026-10-20T19:10:00.000Z',
        );
      final c = await _abrir(tester, repo);
      _firmarAmbos(c);

      await _confirmar(tester);

      expect(find.text('Retraso de 3 horas'), findsOneWidget);
      expect(find.text('A tiempo'), findsNothing);
    });

    testWidgets(
      'si la respuesta no trae la fecha, usa la hora del dispositivo',
      (tester) async {
        final repo = PrestamosRepoFalso()
          ..resultadoDevolucion = const ResultadoDevolucion(
            devolucionId: 15,
            folio: 'DEV-2026-0015',
            diasRetraso: 0,
            estadoActivo: EstadoActivoDevuelto.disponible,
          );
        final c = await _abrir(tester, repo);
        _firmarAmbos(c);

        await _confirmar(tester);

        // Reloj de la prueba: 19/10 08:00 a.m.
        expect(find.text('Devolución registrada'), findsOneWidget);
        expect(find.text('08:00 a.m. 19/10/2026'), findsOneWidget);
      },
    );

    testWidgets('"Volver a préstamos" cierra el diálogo', (tester) async {
      final c = await _abrir(tester, PrestamosRepoFalso());
      _firmarAmbos(c);
      await _confirmar(tester);

      await tester.tap(find.text('Volver a préstamos'));
      await tester.pumpAndSettle();

      expect(find.text('Devolución registrada'), findsNothing);
      expect(find.text('Abrir'), findsOneWidget);
    });
  });

  test('si el diálogo se cierra mientras se envía, no falla y sí recarga las listas', () async {
    final repo = PrestamosRepoFalso()..devolucionPendiente = Completer<void>();
    final c = ProviderContainer(
      overrides: [proveedorPrestamosRepositorio.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    final sub = c.listen(registrarDevolucionProvider, (_, _) {});
    c.listen(panelPrestamosProvider, (_, _) {});
    await c.read(panelPrestamosProvider.future);
    final antes = repo.panelPedidos.length;

    final control = _control(c)
      ..setFirmaEntrega(_png)
      ..setFirmaRecibe(_png);
    final envio = control.confirmar(_prestamo);

    // Se cierra el diálogo: nadie escucha y el controlador se descarta.
    sub.close();
    await Future<void>.delayed(Duration.zero);
    repo.devolucionPendiente!.complete();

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
    c.listen(registrarDevolucionProvider, (_, _) {});
    c.listen(notificacionesProvider, (_, _) {});
    await c.read(controladorSesionProvider.future);
    expect((await c.read(notificacionesProvider.future)).noLeidas, 1);

    // El servidor ya no manda el aviso de un préstamo cerrado.
    repoAvisos.avisos = [];
    final control = _control(c)
      ..setFirmaEntrega(_png)
      ..setFirmaRecibe(_png);
    expect(await control.confirmar(_prestamo), isTrue);

    expect((await c.read(notificacionesProvider.future)).noLeidas, 0);
  });

  testWidgets('mientras se envía, "atrás" no cierra el diálogo', (
    tester,
  ) async {
    final repo = PrestamosRepoFalso()..devolucionPendiente = Completer<void>();
    final c = await _abrir(tester, repo);
    _firmarAmbos(c);
    await tester.pump();

    final boton = find.widgetWithText(FilledButton, 'Confirmar devolución');
    await tester.ensureVisible(boton);
    await tester.tap(boton);
    await tester.pump();
    expect(_control(c).state.enviando, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Registrar devolución'), findsOneWidget);

    repo.devolucionPendiente!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Devolución registrada'), findsOneWidget);
  });

  test(
    'al registrar se recargan los préstamos activos y el historial',
    () async {
      final repo = PrestamosRepoFalso();
      final c = ProviderContainer(
        overrides: [proveedorPrestamosRepositorio.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      c.listen(registrarDevolucionProvider, (_, _) {});
      // Las listas de la pantalla de préstamos están cargadas.
      c.listen(panelPrestamosProvider, (_, _) {});
      await c.read(panelPrestamosProvider.future);
      final pedidosAntes = repo.panelPedidos.length;

      _control(c)
        ..setFirmaEntrega(_png)
        ..setFirmaRecibe(_png);
      final ok = await _control(c).confirmar(_prestamo);
      await c.read(panelPrestamosProvider.future);

      expect(ok, isTrue);
      expect(repo.panelPedidos.length, greaterThan(pedidosAntes));
      expect(repo.panelPedidos.last.pagina, 1);
    },
  );

  testWidgets('"Registrar devolución" del detalle abre este formulario', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      retry: reintentoProveedores,
      overrides: [
        proveedorPrestamosRepositorio.overrideWithValue(PrestamosRepoFalso()),
        almacenistaActualProvider.overrideWithValue('Pedro Luna Olivarría'),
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

    final registrar = find.widgetWithText(FilledButton, 'Registrar devolución');
    await tester.ensureVisible(registrar);
    await tester.tap(registrar);
    await tester.pumpAndSettle();

    expect(find.text('Detalle del préstamo'), findsNothing);
    expect(find.text('Confirmar devolución'), findsOneWidget);
    expect(find.text('ACT-020'), findsOneWidget);
  });
}
