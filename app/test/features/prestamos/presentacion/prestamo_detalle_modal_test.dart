import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/presentacion/widgets/prestamo_detalle_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

PrestamoDetalle loan({
  String estado = 'ACTIVO',
  SeguimientoPrestamo seguimiento = SeguimientoPrestamo.vigente,
  String cumplimiento = 'VIGENTE',
  int? diasRestantes = 2,
  int? diasRetraso,
  DevolucionDetalle? devolucion,
  ReporteRobo? reporteRobo,
}) =>
    PrestamoDetalle(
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
      solicitante: const PrestamoSolicitante(trabajadorId: 15, nombre: 'Mario Acosta'),
      prestadoEn: '2026-10-17T15:57:00.000Z',
      fechaPrevista: '2026-10-20T15:57:00.000Z',
      diasPrestamo: 3,
      devolucion: devolucion,
      reporteRobo: reporteRobo,
    );

Future<void> pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('isOpen=false no muestra nada', (tester) async {
    await pump(tester, PrestamoDetalleModal(isOpen: false, onClose: () {}, loan: loan()));
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('muestra información general HU10 + 4 estados enPrestamo', (tester) async {
    await pump(tester, PrestamoDetalleModal(isOpen: true, onClose: () {}, loan: loan()));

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
    expect(find.text('Solicitante'), findsOneWidget);
    expect(find.text('Mario Acosta (15)'), findsOneWidget);
    expect(find.text('Fecha y hora de préstamo'), findsOneWidget);
    expect(find.text('08:57 a.m. 17/10/2026'), findsOneWidget);
    expect(find.text('Quedan 2 días'), findsWidgets);
    expect(find.text('Cerrar'), findsOneWidget);
    expect(find.text('Registrar devolución'), findsOneWidget);
  });

  testWidgets('estado vencido: Retraso de X días + Cancelar + Registrar + Robo', (tester) async {
    var registrada = false;
    var robo = false;
    await pump(tester, PrestamoDetalleModal(
      isOpen: true,
      onClose: () {},
      loan: loan(seguimiento: SeguimientoPrestamo.vencido, cumplimiento: 'VENCIDO', diasRestantes: null, diasRetraso: 3),
      onRegisterReturn: () => registrada = true,
      onReportLost: () => robo = true,
    ));

    expect(find.text('Retraso de 3 días'), findsWidgets);
    expect(find.text('Cancelar'), findsOneWidget);
    expect(find.text('Registrar devolución'), findsOneWidget);
    expect(find.text('Robo o extravío'), findsOneWidget);

    final btnRegistrar = find.widgetWithText(FilledButton, 'Registrar devolución');
    await tester.ensureVisible(btnRegistrar);
    await tester.pump();
    await tester.tap(btnRegistrar);
    expect(registrada, isTrue);

    final btnRobo = find.widgetWithText(TextButton, 'Robo o extravío');
    await tester.ensureVisible(btnRobo);
    await tester.pump();
    await tester.tap(btnRobo);
    expect(robo, isTrue);
  });

  testWidgets('estado aTiempo: A tiempo + condición devolución', (tester) async {
    await pump(tester, PrestamoDetalleModal(
      isOpen: true,
      onClose: () {},
      loan: loan(
        estado: 'DEVUELTO',
        seguimiento: SeguimientoPrestamo.devuelto,
        cumplimiento: 'A_TIEMPO',
        diasRestantes: null,
        devolucion: const DevolucionDetalle(
          folio: 'DEV-2026-0010',
          devueltoEn: '2026-10-22T15:57:00.000Z',
          condicion: 'BUEN_ESTADO',
          diasRetraso: 0,
        ),
      ),
    ));

    expect(find.text('A tiempo'), findsWidgets);
    expect(find.text('Condición de la devolución'), findsOneWidget);
    expect(find.text('Buen estado'), findsOneWidget);
    expect(find.text('Cerrar'), findsOneWidget);
    expect(find.text('Registrar devolución'), findsNothing);
  });

  testWidgets('estado roboExtravio: declaración de robo/extravío', (tester) async {
    await pump(tester, PrestamoDetalleModal(
      isOpen: true,
      onClose: () {},
      loan: loan(
        estado: 'ROBO_EXTRAVIO',
        seguimiento: SeguimientoPrestamo.roboExtravio,
        cumplimiento: 'ROBO_EXTRAVIO',
        diasRestantes: null,
        reporteRobo: const ReporteRobo(folio: 'RR-1', declaracion: 'No se encuentra el equipo.', reportadoEn: '2026-10-25T10:00:00.000Z'),
      ),
    ));

    expect(find.text('Robo o extravío'), findsWidgets);
    expect(find.text('No se encuentra el equipo.'), findsOneWidget);
    expect(find.text('Declaración de robo/extravío'), findsOneWidget);
    expect(find.text('Cerrar'), findsOneWidget);
  });

  testWidgets('Cerrar y Escape llaman onClose', (tester) async {
    var cerrado = 0;
    await pump(tester, PrestamoDetalleModal(isOpen: true, onClose: () => cerrado++, loan: loan()));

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

  testWidgets('punto 4: CON_RETRASO con 0 días -> Retraso de 0 días en ambas píldoras', (tester) async {
    await pump(tester, PrestamoDetalleModal(
      isOpen: true,
      onClose: () {},
      loan: loan(
        estado: 'DEVUELTO',
        seguimiento: SeguimientoPrestamo.devuelto,
        cumplimiento: 'CON_RETRASO',
        diasRestantes: null,
        diasRetraso: 0,
        devolucion: const DevolucionDetalle(
          folio: 'DEV-2026-0010',
          devueltoEn: '2026-11-23T17:00:00.000Z',
          condicion: 'BUEN_ESTADO',
          diasRetraso: 0,
        ),
      ),
    ));

    // Píldora principal + fila "Estado de cumplimiento" + píldora de
    // "Condición de la devolución" coinciden.
    expect(find.text('Retraso de 0 días'), findsNWidgets(3));
    expect(find.text('A tiempo'), findsNothing);
  });
}
