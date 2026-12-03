import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/red/cliente_api.dart';
import 'package:almacen_itson/features/alertas/datos/notificacion.dart';
import 'package:almacen_itson/features/alertas/datos/notificaciones_repositorio.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../apoyo/adaptador_http_falso.dart';

const avisoJson = {
  'id': 12,
  'tipo': 'PRESTAMO_VENCIDO',
  'titulo': 'Préstamo vencido',
  'mensaje': 'Taladro TAL-001 con Juan Pérez Soto · 2 día(s) de retraso',
  'referenciaTipo': 'prestamos',
  'referenciaId': 40,
  'fechaAviso': '2026-12-02',
  'leidaEn': null,
  'creadoEn': '2026-12-02T15:30:00.000Z',
};

({Dio dio, AdaptadorHttpFalso servidor}) _crear({int estado = 200, Object? cuerpo}) {
  final servidor = AdaptadorHttpFalso(estado: estado, cuerpo: cuerpo);
  final dio = crearClienteApi(
    urlBase: 'http://api/api/v1',
    obtenerToken: () async => 'token',
    adaptador: servidor,
  );
  return (dio: dio, servidor: servidor);
}

void main() {
  group('NotificacionesRepositorio.listar', () {
    test('lee los avisos y el conteo de GET /notificaciones', () async {
      final (:dio, :servidor) = _crear(cuerpo: {
        'notificaciones': [avisoJson],
        'noLeidas': 1,
      });

      final r = await NotificacionesRepositorio(dio).listar();

      expect(servidor.ultimaPeticion!.method, 'GET');
      expect(servidor.ultimaPeticion!.path, '/notificaciones');
      expect(r.noLeidas, 1);
      final aviso = r.notificaciones.single;
      expect(aviso.id, 12);
      expect(aviso.tipo, Notificacion.tipoPrestamoVencido);
      expect(aviso.referenciaId, 40);
      expect(aviso.esDePrestamo, isTrue);
      expect(aviso.fechaAviso, '2026-12-02');
      expect(aviso.leidaEn, isNull);
    });

    test('sin avisos devuelve lista vacía y conteo 0', () async {
      final (:dio, servidor: _) = _crear(cuerpo: {'notificaciones': [], 'noLeidas': 0});

      final r = await NotificacionesRepositorio(dio).listar();

      expect(r.notificaciones, isEmpty);
      expect(r.noLeidas, 0);
    });

    test('un error del servidor llega como ErrorNegocio', () async {
      final (:dio, servidor: _) = _crear(
        estado: 403,
        cuerpo: {'codigo': 'SIN_PERMISO', 'mensaje': 'No tienes permiso.'},
      );

      await expectLater(
        NotificacionesRepositorio(dio).listar(),
        throwsA(isA<ErrorNegocio>()
            .having((e) => e.codigo, 'codigo', 'SIN_PERMISO')
            .having((e) => e.estadoHttp, 'estadoHttp', 403)),
      );
    });

    test('sin red llega como SIN_CONEXION', () async {
      final servidor = AdaptadorHttpFalso(falloDeRed: true);
      final dio = crearClienteApi(
        urlBase: 'http://api/api/v1',
        obtenerToken: () async => 'token',
        adaptador: servidor,
      );

      await expectLater(
        NotificacionesRepositorio(dio).listar(),
        throwsA(isA<ErrorNegocio>()
            .having((e) => e.codigo, 'codigo', ErrorNegocio.codigoSinConexion)),
      );
    });
  });

  group('NotificacionesRepositorio.marcarLeidas', () {
    test('con id manda ese id y devuelve los que quedan sin leer', () async {
      final (:dio, :servidor) = _crear(cuerpo: {'actualizadas': 1, 'noLeidas': 2});

      final restantes = await NotificacionesRepositorio(dio).marcarLeidas(id: 12);

      expect(servidor.ultimaPeticion!.method, 'PATCH');
      expect(servidor.ultimaPeticion!.path, '/notificaciones/leidas');
      expect(servidor.ultimaPeticion!.data, {'id': 12});
      expect(restantes, 2);
    });

    test('sin id manda el cuerpo vacío para marcar todos', () async {
      final (:dio, :servidor) = _crear(cuerpo: {'actualizadas': 3, 'noLeidas': 0});

      final restantes = await NotificacionesRepositorio(dio).marcarLeidas();

      expect(servidor.ultimaPeticion!.data, isEmpty);
      expect(restantes, 0);
    });
  });
}
