import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/red/cliente_api.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/datos/robo_extravio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../apoyo/adaptador_http_falso.dart';

final _robo = DeclaracionRoboExtravio(
  tipo: TipoIncidente.robo,
  fecha: DateTime(2026, 10, 18),
  hora: 14,
  minuto: 5,
  lugar: '  Estacionamiento norte ',
  descripcion: ' Lo sacaron del carro.  ',
);

void main() {
  group('DeclaracionRoboExtravio.toJson', () {
    test('manda la declaración y cada dato del incidente por separado', () {
      expect(_robo.toJson(), {
        'declaracion': 'Lo sacaron del carro.',
        'tipo': 'ROBO',
        'fechaIncidente': '2026-10-18',
        'horaIncidente': '14:05',
        'lugar': 'Estacionamiento norte',
      });
    });

    test('sin hora no manda horaIncidente', () {
      final json = DeclaracionRoboExtravio(
        tipo: TipoIncidente.extravio,
        fecha: DateTime(2026, 10, 5),
        lugar: 'Taller',
        descripcion: 'No se encontró al terminar el turno.',
      ).toJson();

      expect(json['tipo'], 'EXTRAVIO');
      expect(json['fechaIncidente'], '2026-10-05');
      expect(json.containsKey('horaIncidente'), isFalse);
    });

    test('las horas de la mañana y la medianoche', () {
      expect(horaLegible(0, 5), '12:05 a.m.');
      expect(horaLegible(9, 0), '09:00 a.m.');
      expect(horaLegible(12, 0), '12:00 p.m.');
    });
  });

  group('ReporteRobo.fromJson (detalle del préstamo)', () {
    test('lee los datos del incidente', () {
      final r = ReporteRobo.fromJson({
        'folio': 'ROB-2026-0001',
        'declaracion': 'Lo sacaron del carro.',
        'reportadoEn': '2026-10-19T15:00:00.000Z',
        'tipo': 'ROBO',
        'fechaIncidente': '2026-10-18',
        'horaIncidente': '14:30',
        'lugar': 'Estacionamiento norte',
      });

      expect(r.tipo, TipoIncidente.robo);
      expect(r.cuandoOcurrio, '18/10/2026 a las 02:30 p.m.');
      expect(r.lugar, 'Estacionamiento norte');
    });

    test('un reporte anterior a AI-103 no tiene datos del incidente', () {
      final r = ReporteRobo.fromJson({
        'folio': 'ROB-2026-0001',
        'declaracion': 'Se perdió.',
        'reportadoEn': '2026-10-19T15:00:00.000Z',
        'tipo': null,
        'fechaIncidente': null,
        'horaIncidente': null,
        'lugar': null,
      });

      expect(r.tipo, isNull);
      expect(r.cuandoOcurrio, isNull);
      expect(r.lugar, isNull);
    });

    test('sin hora muestra solo el día', () {
      final r = ReporteRobo.fromJson({
        'folio': 'ROB-2026-0001',
        'declaracion': 'Se perdió.',
        'reportadoEn': '2026-10-19T15:00:00.000Z',
        'fechaIncidente': '2026-10-05',
      });

      expect(r.cuandoOcurrio, '05/10/2026');
    });
  });

  group('PrestamosRepositorio.reportarRoboExtravio', () {
    ({PrestamosRepositorio repo, AdaptadorHttpFalso servidor}) crear({
      int estado = 201,
      Object? cuerpo,
    }) {
      final servidor = AdaptadorHttpFalso(estado: estado, cuerpo: cuerpo);
      final dio = crearClienteApi(
        urlBase: 'http://api/api/v1',
        obtenerToken: () async => 'token',
        adaptador: servidor,
      );
      return (repo: PrestamosRepositorio(dio), servidor: servidor);
    }

    test(
      'hace POST /prestamos/:id/robo-extravio y devuelve el folio ROB-',
      () async {
        final (:repo, :servidor) = crear(cuerpo: {'folio': 'ROB-2026-0001'});

        final folio = await repo.reportarRoboExtravio(40, _robo);

        final peticion = servidor.ultimaPeticion!;
        expect(peticion.method, 'POST');
        expect(peticion.path, '/prestamos/40/robo-extravio');
        expect(peticion.data, _robo.toJson());
        expect(folio, 'ROB-2026-0001');
      },
    );

    test('la fecha rechazada por la base llega como ErrorNegocio', () {
      final (:repo, servidor: _) = crear(
        estado: 422,
        cuerpo: {
          'codigo': 'FECHA_INCIDENTE_INVALIDA',
          'mensaje': 'La fecha del incidente no puede ser futura.',
        },
      );

      expect(
        () => repo.reportarRoboExtravio(40, _robo),
        throwsA(
          isA<ErrorNegocio>()
              .having((e) => e.codigo, 'codigo', 'FECHA_INCIDENTE_INVALIDA')
              .having(
                (e) => e.mensaje,
                'mensaje',
                'La fecha del incidente no puede ser futura.',
              ),
        ),
      );
    });
  });
}
