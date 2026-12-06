import 'package:almacen_itson/core/tema/tema.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/datos/robo_extravio.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/etiqueta_seguimiento.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/prestamo_detalle_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Fecha prevista de todos los préstamos de prueba: 20/10/2026 08:57 a.m. (Hermosillo).
PrestamoDetalle loan({
  String estado = 'ACTIVO',
  SeguimientoPrestamo seguimiento = SeguimientoPrestamo.vigente,
  String cumplimiento = 'VIGENTE',
  int? diasRestantes = 2,
  int? diasRetraso,
  DevolucionDetalle? devolucion,
  ReporteRobo? reporteRobo,
}) => PrestamoDetalle(
  id: 1,
  folio: 'PRE-2026-0001',
  campusId: 1,
  estado: estado,
  seguimiento: seguimiento,
  cumplimiento: cumplimiento,
  diasRestantes: diasRestantes,
  diasRetraso: diasRetraso,
  activo: const PrestamoDetalleActivo(
    id: 9,
    codigo: '912391',
    nombre: 'Rotomartillo',
    modelo: 'DCF887D2',
    numeroSerie: '2023351982',
  ),
  solicitante: const PrestamoSolicitante(
    trabajadorId: 15,
    nombre: 'Mario Acosta',
  ),
  prestadoEn: '2026-10-17T15:57:00.000Z',
  fechaPrevista: '2026-10-20T15:57:00.000Z',
  devueltoEn: devolucion?.devueltoEn,
  diasPrestamo: 3,
  devolucion: devolucion,
  reporteRobo: reporteRobo,
);

PrestamoDetalle devuelto({
  required String cumplimiento,
  required String devueltoEn,
  required int diasRetraso,
}) => loan(
  estado: 'DEVUELTO',
  seguimiento: SeguimientoPrestamo.devuelto,
  cumplimiento: cumplimiento,
  diasRestantes: null,
  diasRetraso: diasRetraso,
  devolucion: DevolucionDetalle(
    folio: 'DEV-2026-0010',
    devueltoEn: devueltoEn,
    condicion: 'BUEN_ESTADO',
    diasRetraso: diasRetraso,
  ),
);

Future<void> pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pumpAndSettle();
}

/// Color de fondo de la primera píldora con ese texto.
Color? fondoPildora(WidgetTester tester, String texto) =>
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

void main() {
  testWidgets('isOpen=false no muestra nada', (tester) async {
    await pump(
      tester,
      PrestamoDetalleModal(isOpen: false, onClose: () {}, loan: loan()),
    );
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('muestra la información general del préstamo', (tester) async {
    await pump(
      tester,
      PrestamoDetalleModal(isOpen: true, onClose: () {}, loan: loan()),
    );

    expect(find.text('Detalle del préstamo'), findsOneWidget);
    expect(find.text('Información general'), findsOneWidget);
    expect(find.text('Código de activo'), findsOneWidget);
    expect(find.text('912391'), findsOneWidget);
    expect(find.text('Modelo'), findsOneWidget);
    expect(find.text('DCF887D2'), findsOneWidget);
    expect(find.text('Número de serie'), findsOneWidget);
    expect(find.text('2023351982'), findsOneWidget);
    expect(find.text('Herramienta'), findsOneWidget);
    expect(find.text('Rotomartillo'), findsOneWidget);
    expect(find.text('Fecha y hora de préstamo'), findsOneWidget);
    expect(find.text('08:57 a.m. 17/10/2026'), findsOneWidget);
    expect(find.text('Quedan 2 días'), findsWidgets);
  });

  testWidgets('el solicitante se muestra solo con su nombre, sin el id', (
    tester,
  ) async {
    await pump(
      tester,
      PrestamoDetalleModal(isOpen: true, onClose: () {}, loan: loan()),
    );

    expect(find.text('Solicitante'), findsOneWidget);
    expect(find.text('Mario Acosta'), findsOneWidget);
    expect(find.textContaining('(15)'), findsNothing);
  });

  group('botones', () {
    // Préstamos abiertos: en plazo, por vencer y vencido.
    final abiertos = {
      'en plazo': loan(),
      'por vencer': loan(
        seguimiento: SeguimientoPrestamo.proximoAVencer,
        cumplimiento: 'PROXIMO_A_VENCER',
        diasRestantes: 0,
      ),
      'vencido': loan(
        seguimiento: SeguimientoPrestamo.vencido,
        cumplimiento: 'VENCIDO',
        diasRestantes: null,
        diasRetraso: 3,
      ),
    };

    for (final MapEntry(key: nombre, value: prestamo) in abiertos.entries) {
      testWidgets(
        'abierto ($nombre): Cerrar, Registrar devolución y Robo / Extravío',
        (tester) async {
          var registrada = false;
          var robo = false;
          await pump(
            tester,
            PrestamoDetalleModal(
              isOpen: true,
              onClose: () {},
              loan: prestamo,
              onRegisterReturn: () => registrada = true,
              onReportLost: () => robo = true,
            ),
          );

          expect(find.widgetWithText(OutlinedButton, 'Cerrar'), findsOneWidget);
          expect(find.text('Cancelar'), findsNothing);

          final btnRegistrar = find.widgetWithText(
            FilledButton,
            'Registrar devolución',
          );
          await tester.ensureVisible(btnRegistrar);
          await tester.pump();
          await tester.tap(btnRegistrar);
          expect(registrada, isTrue);

          final btnRobo = find.widgetWithText(TextButton, 'Robo / Extravío');
          await tester.ensureVisible(btnRobo);
          await tester.pump();
          await tester.tap(btnRobo);
          expect(robo, isTrue);
        },
      );
    }

    testWidgets(
      'abierto sin acciones conectadas: los botones se ven deshabilitados y lo explican',
      (tester) async {
        await pump(
          tester,
          PrestamoDetalleModal(isOpen: true, onClose: () {}, loan: loan()),
        );

        final registrar = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Registrar devolución'),
        );
        final robo = tester.widget<TextButton>(
          find.widgetWithText(TextButton, 'Robo / Extravío'),
        );
        expect(registrar.onPressed, isNull);
        expect(robo.onPressed, isNull);
        expect(find.byTooltip('Disponible próximamente'), findsNWidgets(2));
        // "Cerrar" sí funciona.
        expect(
          tester
              .widget<OutlinedButton>(
                find.widgetWithText(OutlinedButton, 'Cerrar'),
              )
              .onPressed,
          isNotNull,
        );
      },
    );

    testWidgets('cerrados (devuelto o robo/extravío): solo "Cerrar"', (
      tester,
    ) async {
      final cerrados = [
        devuelto(
          cumplimiento: 'CON_RETRASO',
          devueltoEn: '2026-10-22T16:30:00.000Z',
          diasRetraso: 2,
        ),
        loan(
          estado: 'ROBO_EXTRAVIO',
          seguimiento: SeguimientoPrestamo.roboExtravio,
          cumplimiento: 'ROBO_EXTRAVIO',
          diasRestantes: null,
          reporteRobo: const ReporteRobo(
            folio: 'RR-1',
            declaracion: 'No se encuentra el equipo.',
            reportadoEn: '2026-10-25T10:00:00.000Z',
          ),
        ),
      ];
      for (final prestamo in cerrados) {
        await pump(
          tester,
          PrestamoDetalleModal(
            isOpen: true,
            onClose: () {},
            loan: prestamo,
            onRegisterReturn: () {},
            onReportLost: () {},
          ),
        );

        expect(find.widgetWithText(OutlinedButton, 'Cerrar'), findsOneWidget);
        expect(find.text('Registrar devolución'), findsNothing);
        expect(find.text('Robo / Extravío'), findsNothing);
      }
    });
  });

  testWidgets('devuelto a tiempo: píldoras verdes y condición de devolución', (
    tester,
  ) async {
    await pump(
      tester,
      PrestamoDetalleModal(
        isOpen: true,
        onClose: () {},
        loan: devuelto(
          cumplimiento: 'A_TIEMPO',
          devueltoEn: '2026-10-19T15:57:00.000Z',
          diasRetraso: 0,
        ),
      ),
    );

    expect(find.text('A tiempo'), findsWidgets);
    expect(fondoPildora(tester, 'A tiempo'), Colores.exitoFondo);
    expect(find.text('Condición de la devolución'), findsOneWidget);
    expect(find.text('Buen estado'), findsOneWidget);
    expect(find.text('Sin retraso'), findsOneWidget);
    expect(find.text('Cerrar'), findsOneWidget);
    expect(find.text('Registrar devolución'), findsNothing);
  });

  testWidgets('devuelto tarde: píldoras naranjas con los días de retraso', (
    tester,
  ) async {
    await pump(
      tester,
      PrestamoDetalleModal(
        isOpen: true,
        onClose: () {},
        loan: devuelto(
          cumplimiento: 'CON_RETRASO',
          devueltoEn: '2026-10-22T16:30:00.000Z',
          diasRetraso: 2,
        ),
      ),
    );

    // Píldora del encabezado, fila "Estado de cumplimiento" y píldora de la devolución.
    expect(find.text('Retraso de 2 días'), findsNWidgets(3));
    expect(fondoPildora(tester, 'Retraso de 2 días'), Colores.tardeFondo);
    expect(find.text('2 días'), findsOneWidget); // fila "Retraso"
  });

  testWidgets(
    'devuelto tarde el mismo día: el retraso se muestra en horas, no "0 días"',
    (tester) async {
      await pump(
        tester,
        PrestamoDetalleModal(
          isOpen: true,
          onClose: () {},
          // Vencía a las 15:57 UTC y se devolvió a las 19:10 UTC: 3 horas después.
          loan: devuelto(
            cumplimiento: 'CON_RETRASO',
            devueltoEn: '2026-10-20T19:10:00.000Z',
            diasRetraso: 0,
          ),
        ),
      );

      expect(find.text('Retraso de 3 horas'), findsNWidgets(3));
      expect(find.text('3 horas'), findsOneWidget); // fila "Retraso"
      expect(find.textContaining('0 días'), findsNothing);
      expect(find.text('A tiempo'), findsNothing);
      expect(fondoPildora(tester, 'Retraso de 3 horas'), Colores.tardeFondo);
    },
  );

  testWidgets('vence mañana: píldora amarilla', (tester) async {
    await pump(
      tester,
      PrestamoDetalleModal(
        isOpen: true,
        onClose: () {},
        loan: loan(
          seguimiento: SeguimientoPrestamo.proximoAVencer,
          cumplimiento: 'PROXIMO_A_VENCER',
          diasRestantes: 1,
        ),
      ),
    );

    expect(find.text('Vence mañana'), findsWidgets);
    expect(fondoPildora(tester, 'Vence mañana'), Colores.avisoFondo);
  });

  testWidgets('en plazo: píldora azul; vencido: píldora roja', (tester) async {
    await pump(
      tester,
      PrestamoDetalleModal(isOpen: true, onClose: () {}, loan: loan()),
    );
    expect(fondoPildora(tester, 'Quedan 2 días'), Colores.infoFondo);

    await pump(
      tester,
      PrestamoDetalleModal(
        isOpen: true,
        onClose: () {},
        loan: loan(
          seguimiento: SeguimientoPrestamo.vencido,
          cumplimiento: 'VENCIDO',
          diasRestantes: null,
          diasRetraso: 3,
        ),
      ),
    );
    expect(fondoPildora(tester, 'Retraso de 3 días'), Colores.peligroFondo);
  });

  testWidgets('robo o extravío: píldoras grises y la declaración', (
    tester,
  ) async {
    await pump(
      tester,
      PrestamoDetalleModal(
        isOpen: true,
        onClose: () {},
        loan: loan(
          estado: 'ROBO_EXTRAVIO',
          seguimiento: SeguimientoPrestamo.roboExtravio,
          cumplimiento: 'ROBO_EXTRAVIO',
          diasRestantes: null,
          reporteRobo: const ReporteRobo(
            folio: 'RR-1',
            declaracion: 'No se encuentra el equipo.',
            reportadoEn: '2026-10-25T10:00:00.000Z',
          ),
        ),
      ),
    );

    // Píldora del encabezado y píldora de la sección de robo/extravío: grises.
    final pildoras = tester
        .widgetList<PildoraEstado>(find.byType(PildoraEstado))
        .where((p) => p.texto == 'Robo o extravío')
        .toList();
    expect(pildoras, hasLength(2));
    for (final p in pildoras) {
      expect(p.fondo, Colores.encabezadoTabla);
      expect(p.color, Colores.textoEtiqueta);
    }
    expect(find.text('No se encuentra el equipo.'), findsOneWidget);
    expect(find.text('Declaración de robo/extravío'), findsOneWidget);
    expect(find.text('Cerrar'), findsOneWidget);
  });

  testWidgets(
    'robo o extravío: muestra el tipo, la fecha y el lugar del incidente',
    (tester) async {
      await pump(
        tester,
        PrestamoDetalleModal(
          isOpen: true,
          onClose: () {},
          loan: loan(
            estado: 'ROBO_EXTRAVIO',
            seguimiento: SeguimientoPrestamo.roboExtravio,
            cumplimiento: 'ROBO_EXTRAVIO',
            diasRestantes: null,
            reporteRobo: const ReporteRobo(
              folio: 'ROB-2026-0001',
              declaracion: 'Lo sacaron del carro.',
              reportadoEn: '2026-10-25T10:00:00.000Z',
              tipo: TipoIncidente.robo,
              fechaIncidente: '2026-10-24',
              horaIncidente: '14:30',
              lugar: 'Estacionamiento norte',
            ),
          ),
        ),
      );

      expect(find.text('Tipo de incidente'), findsOneWidget);
      expect(find.text('Robo'), findsOneWidget);
      expect(find.text('Fecha del incidente'), findsOneWidget);
      expect(find.text('24/10/2026 a las 02:30 p.m.'), findsOneWidget);
      expect(find.text('Lugar del incidente'), findsOneWidget);
      expect(find.text('Estacionamiento norte'), findsOneWidget);
    },
  );

  testWidgets('Cerrar y Escape llaman onClose', (tester) async {
    var cerrado = 0;
    await pump(
      tester,
      PrestamoDetalleModal(
        isOpen: true,
        onClose: () => cerrado++,
        loan: loan(),
      ),
    );

    final btnCerrar = find.widgetWithText(OutlinedButton, 'Cerrar');
    await tester.ensureVisible(btnCerrar);
    await tester.pump();
    await tester.tap(btnCerrar);
    await tester.pump();
    expect(cerrado, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(cerrado, 2);
  });
}
