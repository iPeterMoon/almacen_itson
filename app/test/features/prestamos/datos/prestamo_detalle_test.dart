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
}) => PrestamoDetalle(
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
  solicitante: const PrestamoSolicitante(
    trabajadorId: 15,
    nombre: 'Mario Acosta',
  ),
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
        'activo': {
          'id': 4,
          'codigo': '912391',
          'nombre': 'Rotomartillo',
          'modelo': 'DCF887D2',
          'numeroSerie': '2023351982',
        },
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
        'activo': {
          'id': 4,
          'codigo': '912391',
          'nombre': 'Rotomartillo',
          'modelo': 'DCF887D2',
          'numeroSerie': '2023351982',
        },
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
        'activo': {
          'id': 4,
          'codigo': '912391',
          'nombre': 'Rotomartillo',
          'modelo': 'DCF887D2',
          'numeroSerie': '2023351982',
        },
        'solicitante': {'trabajadorId': 15, 'nombre': 'Mario Acosta'},
        'prestadoEn': '2026-10-17T15:57:00.000Z',
        'fechaPrevista': '2026-10-20T15:57:00.000Z',
        'diasPrestamo': 3,
        'devolucion': null,
        'reporteRobo': {
          'folio': 'RR-1',
          'declaracion': 'No se encuentra el equipo.',
          'reportadoEn': '2026-10-25T10:00:00.000Z',
        },
      });

      expect(p.estadoModal, PrestamoDetalleEstado.roboExtravio);
      expect(p.reporteRobo!.declaracion, 'No se encuentra el equipo.');
      expect(textoCumplimientoDetalle(p), 'Robo o extravío');
    });
  });

  group('textoCumplimientoDetalle (HU10)', () {
    PrestamoDetalle devueltoEl(
      String devueltoEn, {
      required String cumplimiento,
      int diasRetraso = 0,
    }) => _base(
      estado: 'DEVUELTO',
      seguimiento: SeguimientoPrestamo.devuelto,
      cumplimiento: cumplimiento,
      diasRetraso: diasRetraso,
      devolucion: DevolucionDetalle(
        folio: 'DEV-1',
        devueltoEn: devueltoEn,
        condicion: 'BUEN_ESTADO',
        diasRetraso: diasRetraso,
      ),
    );

    PrestamoDetalle vencido({int diasRetraso = 0}) => _base(
      seguimiento: SeguimientoPrestamo.vencido,
      cumplimiento: 'VENCIDO',
      diasRetraso: diasRetraso,
    );

    test('A tiempo', () {
      expect(
        textoCumplimientoDetalle(
          devueltoEl('2026-10-19T15:57:00.000Z', cumplimiento: 'A_TIEMPO'),
        ),
        'A tiempo',
      );
    });

    test('en plazo: Quedan X días, con singular "Queda 1 día"', () {
      expect(
        textoCumplimientoDetalle(_base(diasRestantes: 2)),
        'Quedan 2 días',
      );
      expect(textoCumplimientoDetalle(_base(diasRestantes: 1)), 'Queda 1 día');
    });

    test('próximo a vencer: Vence hoy o Vence mañana (no "Quedan 0 días")', () {
      PrestamoDetalle proximo(int dias) => _base(
        seguimiento: SeguimientoPrestamo.proximoAVencer,
        cumplimiento: 'PROXIMO_A_VENCER',
        diasRestantes: dias,
      );
      expect(textoCumplimientoDetalle(proximo(0)), 'Vence hoy');
      expect(textoCumplimientoDetalle(proximo(1)), 'Vence mañana');
    });

    test('vencido: Retraso de X días', () {
      expect(
        textoCumplimientoDetalle(vencido(diasRetraso: 3)),
        'Retraso de 3 días',
      );
      expect(
        textoCumplimientoDetalle(vencido(diasRetraso: 1)),
        'Retraso de 1 día',
      );
    });

    // Vencía el 20/10 a las 15:57 UTC: el mismo día, pasada la hora, el servidor
    // manda 0 días de retraso, así que se cuentan las horas hasta ahora.
    test('vencido el mismo día: Retraso de X horas (no "0 días")', () {
      expect(
        textoCumplimientoDetalle(
          vencido(),
          ahora: DateTime.utc(2026, 10, 20, 20, 30),
        ),
        'Retraso de 4 horas',
      );
      expect(
        textoCumplimientoDetalle(
          vencido(),
          ahora: DateTime.utc(2026, 10, 20, 17, 0),
        ),
        'Retraso de 1 hora',
      );
      expect(
        textoCumplimientoDetalle(
          vencido(),
          ahora: DateTime.utc(2026, 10, 20, 16, 20),
        ),
        'Retraso de menos de 1 hora',
      );
    });

    test('devuelto tarde: Retraso de X días', () {
      final p = devueltoEl(
        '2026-10-22T16:30:00.000Z',
        cumplimiento: 'CON_RETRASO',
        diasRetraso: 2,
      );
      expect(textoCumplimientoDetalle(p), 'Retraso de 2 días');
      expect(duracionRetrasoDetalle(p), '2 días');
    });

    // CON_RETRASO con 0 días: devuelto el mismo día, después de la hora prevista.
    test('devuelto tarde el mismo día: Retraso de X horas (no "0 días")', () {
      final p = devueltoEl(
        '2026-10-20T19:10:00.000Z',
        cumplimiento: 'CON_RETRASO',
      );
      expect(conRetrasoDetalle(p), isTrue);
      expect(textoCumplimientoDetalle(p), 'Retraso de 3 horas');
      expect(duracionRetrasoDetalle(p), '3 horas');
    });

    test('sin fecha de devolución para calcularlo dice "Con retraso"', () {
      final p = devueltoEl('', cumplimiento: 'CON_RETRASO');
      expect(textoCumplimientoDetalle(p), 'Con retraso');
    });
  });

  group('cumplimientoDetalle (color de las píldoras)', () {
    test('cada estado del préstamo tiene su categoría', () {
      expect(
        cumplimientoDetalle(
          _base(
            estado: 'DEVUELTO',
            seguimiento: SeguimientoPrestamo.devuelto,
            cumplimiento: 'A_TIEMPO',
          ),
        ),
        Cumplimiento.aTiempo,
      );
      expect(
        cumplimientoDetalle(
          _base(
            estado: 'DEVUELTO',
            seguimiento: SeguimientoPrestamo.devuelto,
            cumplimiento: 'CON_RETRASO',
          ),
        ),
        Cumplimiento.tarde,
      );
      expect(
        cumplimientoDetalle(_base(diasRestantes: 3)),
        Cumplimiento.enPlazo,
      );
      expect(
        cumplimientoDetalle(
          _base(
            seguimiento: SeguimientoPrestamo.proximoAVencer,
            cumplimiento: 'PROXIMO_A_VENCER',
            diasRestantes: 0,
          ),
        ),
        Cumplimiento.porVencer,
      );
      expect(
        cumplimientoDetalle(
          _base(
            seguimiento: SeguimientoPrestamo.vencido,
            cumplimiento: 'VENCIDO',
            diasRetraso: 2,
          ),
        ),
        Cumplimiento.retrasado,
      );
      expect(
        cumplimientoDetalle(
          _base(
            estado: 'ROBO_EXTRAVIO',
            seguimiento: SeguimientoPrestamo.roboExtravio,
            cumplimiento: 'ROBO_EXTRAVIO',
          ),
        ),
        Cumplimiento.roboExtravio,
      );
    });
  });

  test('CondicionDevolucion BUEN_ESTADO/DANADO', () {
    expect(CondicionDevolucion.desdeApi('BUEN_ESTADO').etiqueta, 'Buen estado');
    expect(CondicionDevolucion.desdeApi('DANADO').etiqueta, 'Dañado');
    expect(CondicionDevolucion.desdeApi('X').etiqueta, '—');
  });
}
