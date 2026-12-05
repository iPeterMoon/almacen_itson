import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:flutter_test/flutter_test.dart';

PrestamoResumen _prestamo(
  SeguimientoPrestamo seguimiento, {
  int? diasRestantes,
  int? diasRetraso,
  String? cumplimiento,
}) => PrestamoResumen(
  id: 1,
  folio: 'PRE-2026-0001',
  custodio: 'Juan Soto',
  herramienta: 'Taladro',
  codigo: '748025',
  seguimiento: seguimiento,
  diasRestantes: diasRestantes,
  diasRetraso: diasRetraso,
  cumplimiento: cumplimiento,
);

void main() {
  group('textoPendiente (tarjetas de "Equipo no devuelto")', () {
    // Vencía el 20/10/2026 a las 15:57 UTC.
    PrestamoResumen vencido(int? diasRetraso) => PrestamoResumen(
      id: 1,
      folio: 'PRE-2026-0001',
      custodio: 'Juan Soto',
      herramienta: 'Taladro',
      codigo: '748025',
      fechaPrevista: '2026-10-20T15:57:00Z',
      seguimiento: SeguimientoPrestamo.vencido,
      diasRetraso: diasRetraso,
    );

    test('con días de retraso: "Retraso de X días"', () {
      expect(textoPendiente(vencido(2)), 'Retraso de 2 días');
      expect(textoPendiente(vencido(1)), 'Retraso de 1 día');
    });

    test('vencido hoy mismo: las horas de retraso en lugar de "Vencido"', () {
      expect(
        textoPendiente(vencido(0), ahora: DateTime.utc(2026, 10, 20, 20, 30)),
        'Retraso de 4 horas',
      );
      expect(
        textoPendiente(vencido(0), ahora: DateTime.utc(2026, 10, 20, 17, 0)),
        'Retraso de 1 hora',
      );
      expect(
        textoPendiente(vencido(0), ahora: DateTime.utc(2026, 10, 20, 16, 10)),
        'Retraso de menos de 1 hora',
      );
    });

    test('próximo a vencer: se entrega hoy o mañana', () {
      PrestamoResumen proximo(int dias) => PrestamoResumen(
        id: 2,
        folio: 'PRE-2026-0002',
        custodio: 'Juan Soto',
        herramienta: 'Taladro',
        codigo: '748026',
        seguimiento: SeguimientoPrestamo.proximoAVencer,
        diasRestantes: dias,
      );
      expect(textoPendiente(proximo(0)), 'Se entrega hoy');
      expect(textoPendiente(proximo(1)), 'Se entrega mañana');
    });
  });

  group('textoSeguimiento (indicador de HU10 E1-E3)', () {
    test('vigente: solo los días que quedan, sin "Activo"', () {
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.vigente, diasRestantes: 3),
        ),
        'Quedan 3 días',
      );
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.vigente, diasRestantes: 1),
        ),
        'Queda 1 día',
      );
      expect(
        textoSeguimiento(_prestamo(SeguimientoPrestamo.vigente)),
        'En plazo',
      );
    });

    test('próximo a vencer: se entrega hoy o queda un día', () {
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.proximoAVencer, diasRestantes: 0),
        ),
        'Próximo a vencer · Se entrega hoy',
      );
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.proximoAVencer, diasRestantes: 1),
        ),
        'Próximo a vencer · Queda 1 día',
      );
    });

    test('vencido: "Vencido · Retraso de X días"', () {
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.vencido, diasRetraso: 2),
        ),
        'Vencido · Retraso de 2 días',
      );
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.vencido, diasRetraso: 1),
        ),
        'Vencido · Retraso de 1 día',
      );
    });

    test('devuelto: a tiempo o con retraso', () {
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.devuelto, cumplimiento: 'A_TIEMPO'),
        ),
        'Devuelto a tiempo',
      );
      expect(
        textoSeguimiento(
          _prestamo(SeguimientoPrestamo.devuelto, cumplimiento: 'CON_RETRASO'),
        ),
        'Devuelto con retraso',
      );
    });
  });

  group('textoCumplimiento (píldora "Estado" del historial)', () {
    test('devuelto: a tiempo o tardío, sin los días de retraso (van en el detalle)', () {
      expect(
        textoCumplimiento(
          _prestamo(SeguimientoPrestamo.devuelto, cumplimiento: 'A_TIEMPO'),
        ),
        'A tiempo',
      );
      expect(
        textoCumplimiento(
          _prestamo(
            SeguimientoPrestamo.devuelto,
            cumplimiento: 'CON_RETRASO',
            diasRetraso: 3,
          ),
        ),
        'Tardío',
      );
      expect(
        textoCumplimiento(
          _prestamo(
            SeguimientoPrestamo.devuelto,
            cumplimiento: 'CON_RETRASO',
            diasRetraso: 1,
          ),
        ),
        'Tardío',
      );
      // Mismo día de la fecha prevista, pero después de la hora.
      expect(
        textoCumplimiento(
          _prestamo(
            SeguimientoPrestamo.devuelto,
            cumplimiento: 'CON_RETRASO',
            diasRetraso: 0,
          ),
        ),
        'Tardío',
      );
    });

    test(
      'sin devolver: días que faltan, vence hoy o mañana, o días de retraso',
      () {
        expect(
          textoCumplimiento(
            _prestamo(SeguimientoPrestamo.vigente, diasRestantes: 4),
          ),
          'Quedan 4 días',
        );
        expect(
          textoCumplimiento(
            _prestamo(SeguimientoPrestamo.proximoAVencer, diasRestantes: 1),
          ),
          'Vence mañana',
        );
        expect(
          textoCumplimiento(
            _prestamo(SeguimientoPrestamo.proximoAVencer, diasRestantes: 0),
          ),
          'Vence hoy',
        );
        expect(
          textoCumplimiento(
            _prestamo(SeguimientoPrestamo.vencido, diasRetraso: 5),
          ),
          'Vencido',
        );
      },
    );

    test('robo o extravío', () {
      expect(
        textoCumplimiento(_prestamo(SeguimientoPrestamo.roboExtravio)),
        'Robo/extravío',
      );
    });
  });

  test('un seguimiento desconocido no rompe la lectura', () {
    expect(
      SeguimientoPrestamo.desdeApi('OTRO'),
      SeguimientoPrestamo.desconocido,
    );
    expect(SeguimientoPrestamo.desdeApi(null), SeguimientoPrestamo.desconocido);
    expect(
      SeguimientoPrestamo.desdeApi('ROBO_EXTRAVIO'),
      SeguimientoPrestamo.roboExtravio,
    );
  });

  test(
    'ConteosSeguimiento.de devuelve el conteo de cada estado y el total',
    () {
      final conteos = ConteosSeguimiento.fromJson({
        'VIGENTE': 5,
        'PROXIMO_A_VENCER': 1,
        'VENCIDO': 3,
      });

      expect(conteos.de(null), 9);
      expect(conteos.de(SeguimientoPrestamo.vigente), 5);
      expect(conteos.de(SeguimientoPrestamo.proximoAVencer), 1);
      expect(conteos.de(SeguimientoPrestamo.vencido), 3);
    },
  );
}
