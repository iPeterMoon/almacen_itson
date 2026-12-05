import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:flutter_test/flutter_test.dart';

PrestamoDetalle _base({
  String estado = 'ACTIVO',
  SeguimientoPrestamo seguimiento = SeguimientoPrestamo.vigente,
  String cumplimiento = 'VIGENTE',
  int? diasRestantes,
  int? diasRetraso,
  DevolucionDetalle? devolucion,
  ReporteRobo? reporteRobo,
}) =>
    PrestamoDetalle(
      id: 40,
      folio: 'PRE-2026-0040',
      campusId: 1,
      estado: estado,
      seguimiento: seguimiento,
      cumplimiento: cumplimiento,
      diasRestantes: diasRestantes,
      diasRetraso: diasRetraso,
      activo: const PrestamoDetalleActivo(
        id: 4,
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

void main() {
  group('PrestamoDetalle.fromJson (GET /prestamos/:id)', () {
    test('parsea activo, solicitante, fechas y estado', () {
      final p = PrestamoDetalle.fromJson({
        'id': 40,
        'folio': 'PRE-2026-0040',
        'boletaFolio': 'BOL-2026-0045',
        'numeroSolicitud': 'SOL-2026-008',
        'campusId': 1,
        'estado': 'DEVUELTO',
        'seguimiento': 'DEVUELTO',
        'cumplimiento': 'A_TIEMPO',
        'diasRestantes': null,
        'diasRetraso': 0,
        'activo': {'id': 4, 'codigo': '912391', 'nombre': 'Rotomartillo', 'modelo': 'DCF887D2', 'numeroSerie': '2023351982'},
        'solicitante': {'trabajadorId': 15, 'nombre': 'Mario Acosta'},
        'prestadoEn': '2026-10-17T15:57:00.000Z',
        'fechaPrevista': '2026-10-20T15:57:00.000Z',
        'devueltoEn': '2026-10-22T15:57:00.000Z',
        'diasPrestamo': 3,
        'devolucion': null,
        'reporteRobo': null,
      });

      expect(p.activo.codigo, '912391');
      expect(p.activo.modelo, 'DCF887D2');
      expect(p.activo.numeroSerie, '2023351982');
      expect(p.activo.nombre, 'Rotomartillo');
      expect(p.solicitante.nombre, 'Mario Acosta');
      expect(p.estadoModal, PrestamoDetalleEstado.aTiempo);
      expect(p.cerrado, isTrue);
    });

    test('parsea devolucion con condicion', () {
      final p = PrestamoDetalle.fromJson({
        'id': 40,
        'folio': 'PRE-2026-0040',
        'campusId': 1,
        'estado': 'DEVUELTO',
        'seguimiento': 'DEVUELTO',
        'cumplimiento': 'CON_RETRASO',
        'activo': {'id': 4, 'codigo': '912391', 'nombre': 'Rotomartillo', 'modelo': 'DCF887D2', 'numeroSerie': '2023351982'},
        'solicitante': {'trabajadorId': 15, 'nombre': 'Mario Acosta'},
        'prestadoEn': '2026-10-17T15:57:00.000Z',
        'fechaPrevista': '2026-10-20T15:57:00.000Z',
        'devueltoEn': '2026-10-22T15:57:00.000Z',
        'diasPrestamo': 3,
        'devolucion': {
          'folio': 'DEV-2026-0010',
          'devueltoEn': '2026-10-22T15:57:00.000Z',
          'condicion': 'DANADO',
          'descripcionDano': 'Empuñadura agrietada',
          'observaciones': null,
          'diasRetraso': 2,
        },
        'reporteRobo': null,
      });

      expect(p.devolucion!.condicionTipo, CondicionDevolucion.danado);
      expect(p.devolucion!.condicionTipo.etiqueta, 'Dañado');
      expect(p.devolucion!.descripcionDano, 'Empuñadura agrietada');
      expect(textoCumplimientoDetalle(p), 'Retraso de 2 días');
    });

    test('parsea reporteRobo y estado 4', () {
      final p = PrestamoDetalle.fromJson({
        'id': 40,
        'folio': 'PRE-2026-0040',
        'campusId': 1,
        'estado': 'ROBO_EXTRAVIO',
        'seguimiento': 'ROBO_EXTRAVIO',
        'cumplimiento': 'ROBO_EXTRAVIO',
        'activo': {'id': 4, 'codigo': '912391', 'nombre': 'Rotomartillo', 'modelo': 'DCF887D2', 'numeroSerie': '2023351982'},
        'solicitante': {'trabajadorId': 15, 'nombre': 'Mario Acosta'},
        'prestadoEn': '2026-10-17T15:57:00.000Z',
        'fechaPrevista': '2026-10-20T15:57:00.000Z',
        'diasPrestamo': 3,
        'devolucion': null,
        'reporteRobo': {'folio': 'RR-1', 'declaracion': 'No se encuentra el equipo.', 'reportadoEn': '2026-10-25T10:00:00.000Z'},
      });

      expect(p.estadoModal, PrestamoDetalleEstado.roboExtravio);
      expect(p.reporteRobo!.declaracion, 'No se encuentra el equipo.');
      expect(textoCumplimientoDetalle(p), 'Robo o extravío');
    });
  });

  group('textoCumplimientoDetalle (HU10)', () {
    test('A tiempo', () {
      expect(textoCumplimientoDetalle(_base(estado: 'DEVUELTO', seguimiento: SeguimientoPrestamo.devuelto, cumplimiento: 'A_TIEMPO')), 'A tiempo');
    });
    test('Quedan X días', () {
      expect(textoCumplimientoDetalle(_base(diasRestantes: 2)), 'Quedan 2 días');
      expect(textoCumplimientoDetalle(_base(diasRestantes: 1)), 'Quedan 1 día');
      expect(textoCumplimientoDetalle(_base(seguimiento: SeguimientoPrestamo.proximoAVencer, cumplimiento: 'PROXIMO_A_VENCER', diasRestantes: 1)), 'Quedan 1 día');
    });
    test('Retraso de X días', () {
      expect(textoCumplimientoDetalle(_base(seguimiento: SeguimientoPrestamo.vencido, cumplimiento: 'VENCIDO', diasRetraso: 3)), 'Retraso de 3 días');
      expect(textoCumplimientoDetalle(_base(seguimiento: SeguimientoPrestamo.vencido, cumplimiento: 'VENCIDO', diasRetraso: 1)), 'Retraso de 1 día');
    });

    // Punto 2: próximo a vencer con 0 días (vence hoy) -> sigue siendo `Quedan X días`.
    test('Quedan 0 días cuando vence hoy', () {
      expect(
        textoCumplimientoDetalle(_base(
          seguimiento: SeguimientoPrestamo.proximoAVencer,
          cumplimiento: 'PROXIMO_A_VENCER',
          diasRestantes: 0,
        )),
        'Quedan 0 días',
      );
    });

    // Punto 3: vencido pero 0 días calendario (pasada la hora, mismo día) -> `Retraso de X días`.
    test('Retraso de 0 días en vencido con 0 días calendario', () {
      expect(
        textoCumplimientoDetalle(_base(
          seguimiento: SeguimientoPrestamo.vencido,
          cumplimiento: 'VENCIDO',
          diasRetraso: 0,
        )),
        'Retraso de 0 días',
      );
    });

    // Punto 4: `CON_RETRASO` con 0 días (mismo día, después de la hora) sigue siendo retraso.
    test('CON_RETRASO con 0 días -> Retraso de 0 días', () {
      final p = _base(
        estado: 'DEVUELTO',
        seguimiento: SeguimientoPrestamo.devuelto,
        cumplimiento: 'CON_RETRASO',
        diasRetraso: 0,
        devolucion: const DevolucionDetalle(
          folio: 'DEV-1', devueltoEn: '', condicion: 'BUEN_ESTADO', diasRetraso: 0,
        ),
      );
      expect(conRetrasoDetalle(p), isTrue);
      expect(textoCumplimientoDetalle(p), 'Retraso de 0 días');
    });
  });

  test('CondicionDevolucion BUEN_ESTADO/DANADO', () {
    expect(CondicionDevolucion.desdeApi('BUEN_ESTADO').etiqueta, 'Buen estado');
    expect(CondicionDevolucion.desdeApi('DANADO').etiqueta, 'Dañado');
    expect(CondicionDevolucion.desdeApi('X').etiqueta, '—');
  });
}
