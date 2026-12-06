import 'dart:convert';
import 'dart:typed_data';

import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/red/cliente_api.dart';
import 'package:almacen_itson/features/prestamos/datos/devolucion.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../apoyo/adaptador_http_falso.dart';

final _entrega = Uint8List.fromList([1, 2, 3]);
final _recibe = Uint8List.fromList([4, 5, 6]);

void main() {
  group('SolicitudDevolucion.toJson', () {
    test('buen estado: condición y firmas en base64, sin descripción', () {
      final json = SolicitudDevolucion(
        condicion: CondicionDevolucion.buenEstado,
        // Lo que se escribió antes de cambiar a "Buen estado" no se manda.
        descripcionDano: 'Broca trabada',
        firmaEntrega: _entrega,
        firmaRecibe: _recibe,
      ).toJson();

      expect(json, {
        'condicion': 'BUEN_ESTADO',
        'firmaEntrega': base64Encode(_entrega),
        'firmaRecibe': base64Encode(_recibe),
      });
    });

    test('dañado: manda la descripción y las observaciones sin espacios', () {
      final json = SolicitudDevolucion(
        condicion: CondicionDevolucion.danado,
        descripcionDano: '  Broca trabada ',
        observaciones: ' Se entregó con estuche  ',
        firmaEntrega: _entrega,
        firmaRecibe: _recibe,
      ).toJson();

      expect(json['condicion'], 'DANADO');
      expect(json['descripcionDano'], 'Broca trabada');
      expect(json['observaciones'], 'Se entregó con estuche');
    });

    test('manda la fecha y hora de devolución en ISO 8601 UTC', () {
      final json = SolicitudDevolucion(
        condicion: CondicionDevolucion.buenEstado,
        devueltoEn: DateTime.utc(2026, 11, 24, 20, 15),
        firmaEntrega: _entrega,
        firmaRecibe: _recibe,
      ).toJson();

      expect(json['devueltoEn'], '2026-11-24T20:15:00.000Z');
    });

    test('observaciones vacías no se mandan', () {
      final json = SolicitudDevolucion(
        condicion: CondicionDevolucion.buenEstado,
        observaciones: '   ',
        firmaEntrega: _entrega,
        firmaRecibe: _recibe,
      ).toJson();

      expect(json.containsKey('observaciones'), isFalse);
    });
  });

  test('ResultadoDevolucion.fromJson lee folio, retraso y nuevo estado', () {
    final r = ResultadoDevolucion.fromJson({
      'devolucionId': 12,
      'folio': 'DEV-2026-0001',
      'diasRetraso': 2,
      'estadoActivo': 'EN_REPARACION',
    });

    expect(r.devolucionId, 12);
    expect(r.folio, 'DEV-2026-0001');
    expect(r.diasRetraso, 2);
    expect(r.estadoActivo, EstadoActivoDevuelto.enReparacion);
    expect(r.estadoActivo.etiqueta, 'En reparación');
    expect(r.devueltoEn, isNull);
    expect(EstadoActivoDevuelto.desdeApi('DISPONIBLE').etiqueta, 'Disponible');
  });

  test('ResultadoDevolucion.fromJson lee devueltoEn del servidor', () {
    final r = ResultadoDevolucion.fromJson({
      'devolucionId': 12,
      'folio': 'DEV-2026-0001',
      'diasRetraso': 0,
      'estadoActivo': 'DISPONIBLE',
      'devueltoEn': '2026-11-25T16:30:00.000Z',
    });

    expect(r.devueltoEn, '2026-11-25T16:30:00.000Z');
  });

  group('PrestamosRepositorio.registrarDevolucion', () {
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

    test('hace POST /prestamos/:id/devolucion y lee la respuesta', () async {
      final (:repo, :servidor) = crear(
        cuerpo: {
          'devolucionId': 12,
          'folio': 'DEV-2026-0001',
          'diasRetraso': 0,
          'estadoActivo': 'DISPONIBLE',
        },
      );

      final r = await repo.registrarDevolucion(
        40,
        SolicitudDevolucion(
          condicion: CondicionDevolucion.buenEstado,
          firmaEntrega: _entrega,
          firmaRecibe: _recibe,
        ),
      );

      final peticion = servidor.ultimaPeticion!;
      expect(peticion.method, 'POST');
      expect(peticion.path, '/prestamos/40/devolucion');
      expect(peticion.headers['Authorization'], 'Bearer token');
      expect((peticion.data as Map)['condicion'], 'BUEN_ESTADO');
      expect(r.folio, 'DEV-2026-0001');
      expect(r.estadoActivo, EstadoActivoDevuelto.disponible);
    });

    test('un préstamo ya cerrado llega como ErrorNegocio con su mensaje', () {
      final (:repo, servidor: _) = crear(
        estado: 409,
        cuerpo: {
          'codigo': 'PRESTAMO_CERRADO',
          'mensaje': 'El préstamo 40 ya está cerrado (devuelto).',
        },
      );

      expect(
        () => repo.registrarDevolucion(
          40,
          SolicitudDevolucion(
            condicion: CondicionDevolucion.buenEstado,
            firmaEntrega: _entrega,
            firmaRecibe: _recibe,
          ),
        ),
        throwsA(
          isA<ErrorNegocio>()
              .having((e) => e.codigo, 'codigo', 'PRESTAMO_CERRADO')
              .having(
                (e) => e.mensaje,
                'mensaje',
                'El préstamo 40 ya está cerrado (devuelto).',
              ),
        ),
      );
    });
  });
}
