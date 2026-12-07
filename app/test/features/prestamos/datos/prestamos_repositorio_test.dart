import 'dart:convert';
import 'dart:typed_data';

import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/core/red/cliente_api.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../apoyo/adaptador_http_falso.dart';

({PrestamosRepositorio repo, AdaptadorHttpFalso servidor}) _crear({
  int estado = 200,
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

// Ejemplo de GET /prestamos del contrato (Swagger).
final _panel = {
  'datos': [
    {
      'id': 40,
      'folio': 'PRE-2026-0040',
      'trabajadorId': 15,
      'custodio': 'Juan Pérez Soto',
      'herramienta': 'Taladro inalámbrico',
      'codigo': 'TAL-001',
      'modelo': 'DCD771',
      'numeroSerie': 'SN-TAL-001',
      'prestadoEn': '2026-11-25T16:00:00.000Z',
      'fechaPrevista': '2026-11-30T16:00:00.000Z',
      'seguimiento': 'VENCIDO',
      'diasRestantes': null,
      'diasRetraso': 2,
    },
  ],
  'total': 3,
  'pagina': 1,
  'porPagina': 8,
  'conteos': {'VIGENTE': 5, 'PROXIMO_A_VENCER': 1, 'VENCIDO': 3},
};

void main() {
  group('obtener (GET /prestamos/:id)', () {
    test('pide /prestamos/id y parsea DetallePrestamo', () async {
      final c = _crear(
        cuerpo: {
          'id': 40,
          'folio': 'PRE-2026-0040',
          'campusId': 1,
          'estado': 'ACTIVO',
          'seguimiento': 'VIGENTE',
          'cumplimiento': 'VIGENTE',
          'diasRestantes': 2,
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
          'reporteRobo': null,
        },
      );

      final p = await c.repo.obtener(40);

      expect(c.servidor.ultimaPeticion!.path, contains('/prestamos/40'));
      expect(p.activo.codigo, '912391');
      expect(p.activo.modelo, 'DCF887D2');
      expect(p.activo.numeroSerie, '2023351982');
      expect(p.solicitante.nombre, 'Mario Acosta');
      expect(p.diasRestantes, 2);
    });

    test('404 PRESTAMO_NO_EXISTE -> ErrorNegocio', () async {
      final c = _crear(
        estado: 404,
        cuerpo: {
          'codigo': 'PRESTAMO_NO_EXISTE',
          'mensaje': 'El préstamo 40 no existe.',
        },
      );
      await expectLater(c.repo.obtener(40), throwsA(isA<ErrorNegocio>()));
    });
  });

  group('panel (GET /prestamos)', () {
    test(
      'manda la búsqueda q sin espacios; con menos de 2 caracteres no la manda',
      () async {
        final (:repo, :servidor) = _crear(cuerpo: _panel);

        await repo.panel(
          pagina: 1,
          porPagina: 8,
          consulta: '  sierra ',
          estado: SeguimientoPrestamo.vigente,
        );
        expect(servidor.ultimaPeticion!.queryParameters, {
          'q': 'sierra',
          'estado': 'VIGENTE',
          'pagina': 1,
          'porPagina': 8,
        });

        await repo.panel(pagina: 1, porPagina: 8, consulta: 's');
        expect(servidor.ultimaPeticion!.queryParameters, {
          'pagina': 1,
          'porPagina': 8,
        });
      },
    );

    test(
      'sin filtros pide solo la página y lee los préstamos y los conteos',
      () async {
        final (:repo, :servidor) = _crear(cuerpo: _panel);

        final pagina = await repo.panel(pagina: 1, porPagina: 8);

        final peticion = servidor.ultimaPeticion!;
        expect(peticion.method, 'GET');
        expect(peticion.path, '/prestamos');
        expect(peticion.queryParameters, {'pagina': 1, 'porPagina': 8});
        expect(peticion.headers['Authorization'], 'Bearer token');

        expect(pagina.total, 3);
        expect(pagina.totalPaginas, 1);
        final p = pagina.items.single;
        expect(p.id, 40);
        expect(p.codigo, 'TAL-001');
        expect(p.herramienta, 'Taladro inalámbrico');
        expect(p.custodio, 'Juan Pérez Soto');
        expect(p.trabajadorId, 15);
        expect(p.fechaPrevista, '2026-11-30T16:00:00.000Z');
        expect(p.seguimiento, SeguimientoPrestamo.vencido);
        expect(p.diasRetraso, 2);
        expect(pagina.conteos.vigentes, 5);
        expect(pagina.conteos.proximosAVencer, 1);
        expect(pagina.conteos.vencidos, 3);
        expect(pagina.conteos.total, 9);
      },
    );

    test('manda el estado con el valor del API y el custodio', () async {
      final (:repo, :servidor) = _crear(cuerpo: _panel);

      await repo.panel(
        pagina: 2,
        porPagina: 8,
        estado: SeguimientoPrestamo.proximoAVencer,
        trabajadorId: 15,
      );

      expect(servidor.ultimaPeticion!.queryParameters, {
        'estado': 'PROXIMO_A_VENCER',
        'trabajadorId': 15,
        'pagina': 2,
        'porPagina': 8,
      });
    });

    test('sin coincidencias responde una página vacía', () async {
      final (:repo, servidor: _) = _crear(
        cuerpo: {
          'datos': [],
          'total': 0,
          'pagina': 1,
          'porPagina': 8,
          'conteos': {},
        },
      );

      final pagina = await repo.panel(pagina: 1, porPagina: 8);

      expect(pagina.items, isEmpty);
      expect(pagina.total, 0);
      expect(pagina.totalPaginas, 1);
      expect(pagina.conteos.total, 0);
    });

    test(
      'un error del servidor llega como ErrorNegocio con su mensaje',
      () async {
        final (:repo, servidor: _) = _crear(
          estado: 400,
          cuerpo: {
            'codigo': 'PETICION_INVALIDA',
            'mensaje': 'La petición tiene datos inválidos.',
          },
        );

        expect(
          () => repo.panel(pagina: 1, porPagina: 8),
          throwsA(
            isA<ErrorNegocio>()
                .having((e) => e.codigo, 'codigo', 'PETICION_INVALIDA')
                .having(
                  (e) => e.mensaje,
                  'mensaje',
                  'La petición tiene datos inválidos.',
                ),
          ),
        );
      },
    );
  });

  group('activos (GET /prestamos/activos, recepción HU9)', () {
    test(
      'busca con q sin espacios y lee custodio, fechas y días de retraso',
      () async {
        final (:repo, :servidor) = _crear(
          cuerpo: {
            'datos': [
              {
                'id': 40,
                'folio': 'PRE-2026-0040',
                'trabajadorId': 15,
                'custodio': 'Juan Pérez Soto',
                'herramienta': 'Taladro inalámbrico',
                'codigo': 'TAL-001',
                'prestadoEn': '2026-11-25T16:00:00.000Z',
                'fechaPrevista': '2026-11-30T16:00:00.000Z',
                'seguimiento': 'VENCIDO',
                'diasRestantes': null,
                'diasRetraso': 2,
              },
            ],
            'total': 1,
            'pagina': 1,
            'porPagina': 8,
          },
        );

        final pagina = await repo.activos(
          pagina: 1,
          porPagina: 8,
          consulta: '  tal-001 ',
        );

        expect(servidor.ultimaPeticion!.method, 'GET');
        expect(servidor.ultimaPeticion!.path, '/prestamos/activos');
        expect(servidor.ultimaPeticion!.queryParameters, {
          'q': 'tal-001',
          'pagina': 1,
          'porPagina': 8,
        });
        final p = pagina.items.single;
        expect(p.custodio, 'Juan Pérez Soto');
        expect(p.herramienta, 'Taladro inalámbrico');
        expect(p.prestadoEn, '2026-11-25T16:00:00.000Z');
        expect(p.fechaPrevista, '2026-11-30T16:00:00.000Z');
        expect(p.seguimiento, SeguimientoPrestamo.vencido);
        expect(p.diasRetraso, 2);
      },
    );

    test('con menos de 2 caracteres no manda q', () async {
      final (:repo, :servidor) = _crear(cuerpo: {'datos': [], 'total': 0});

      await repo.activos(pagina: 1, porPagina: 8, consulta: 'a');

      expect(servidor.ultimaPeticion!.queryParameters, {
        'pagina': 1,
        'porPagina': 8,
      });
    });
  });

  group('historial (GET /prestamos/historial)', () {
    final historial = {
      'datos': [
        {
          'id': 41,
          'folio': 'PRE-2026-0041',
          'trabajadorId': 15,
          'custodio': 'Mario Acosta',
          'herramienta': 'Rotomartillo',
          'codigo': '912391',
          'prestadoEn': '2026-10-15T15:40:00.000Z',
          'fechaPrevista': '2026-10-20T15:40:00.000Z',
          'devueltoEn': '2026-10-20T16:50:00.000Z',
          'condicion': 'BUEN_ESTADO',
          'seguimiento': 'DEVUELTO',
          'cumplimiento': 'A_TIEMPO',
          'diasRestantes': null,
          'diasRetraso': 0,
        },
      ],
      'total': 40,
      'pagina': 2,
      'porPagina': 12,
    };

    test('busca con q y lee la devolución', () async {
      final (:repo, :servidor) = _crear(cuerpo: historial);

      final pagina = await repo.historial(
        pagina: 2,
        porPagina: 12,
        consulta: '  rotomar ',
      );

      expect(servidor.ultimaPeticion!.path, '/prestamos/historial');
      expect(servidor.ultimaPeticion!.queryParameters, {
        'q': 'rotomar',
        'pagina': 2,
        'porPagina': 12,
      });
      expect(pagina.total, 40);
      expect(pagina.totalPaginas, 4);
      final p = pagina.items.single;
      expect(p.devueltoEn, '2026-10-20T16:50:00.000Z');
      expect(p.seguimiento, SeguimientoPrestamo.devuelto);
      expect(p.cumplimiento, 'A_TIEMPO');
    });

    test(
      'con menos de 2 caracteres no manda q (el servidor respondería 400)',
      () async {
        final (:repo, :servidor) = _crear(cuerpo: historial);

        await repo.historial(pagina: 1, porPagina: 12, consulta: ' a ');

        expect(servidor.ultimaPeticion!.queryParameters, {
          'pagina': 1,
          'porPagina': 12,
        });
      },
    );

    test('si la respuesta no trae la página usa la que se pidió', () async {
      final (:repo, servidor: _) = _crear(cuerpo: {'datos': [], 'total': 0});

      final pagina = await repo.historial(pagina: 3, porPagina: 12);

      expect(pagina.pagina, 3);
      expect(pagina.porPagina, 12);
    });
  });

  group('exportar (GET /prestamos/exportar, AI-118)', () {
    // Bytes con forma de .xlsx (un .xlsx es un ZIP y empieza con "PK").
    final excel = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 1, 2, 3]);

    ({PrestamosRepositorio repo, _ServidorArchivoFalso servidor}) crear({
      int estado = 200,
      List<int>? bytes,
      Map<String, List<String>> encabezados = const {},
    }) {
      final servidor = _ServidorArchivoFalso(
        estado: estado,
        bytes: bytes ?? excel,
        encabezados: encabezados,
      );
      final dio = crearClienteApi(
        urlBase: 'http://api/api/v1',
        obtenerToken: () async => 'token',
        adaptador: servidor,
      );
      return (repo: PrestamosRepositorio(dio), servidor: servidor);
    }

    test(
      'pide el Excel del historial con la búsqueda y lee nombre, bytes y total',
      () async {
        final (:repo, :servidor) = crear(
          encabezados: {
            'content-disposition': [
              'attachment; filename="prestamos-2026-12-06.xlsx"',
            ],
            'x-total-resultados': ['13'],
          },
        );

        final archivo = await repo.exportar(
          vista: VistaExportacionPrestamos.historial,
          consulta: '  taladro ',
        );

        expect(servidor.ultimaPeticion!.path, '/prestamos/exportar');
        expect(servidor.ultimaPeticion!.queryParameters, {
          'vista': 'historial',
          'q': 'taladro',
        });
        expect(archivo.nombre, 'prestamos-2026-12-06.xlsx');
        expect(archivo.bytes, excel);
        expect(archivo.total, 13);
        expect(archivo.recortado, isFalse);
      },
    );

    test(
      'del panel manda vista=panel y los filtros de estado y custodio',
      () async {
        final (:repo, :servidor) = crear();

        await repo.exportar(
          vista: VistaExportacionPrestamos.panel,
          estado: SeguimientoPrestamo.vencido,
          trabajadorId: 15,
        );

        expect(servidor.ultimaPeticion!.queryParameters, {
          'vista': 'panel',
          'estado': 'VENCIDO',
          'trabajadorId': 15,
        });
      },
    );

    test('con menos de 2 caracteres no manda q', () async {
      final (:repo, :servidor) = crear();

      await repo.exportar(
        vista: VistaExportacionPrestamos.panel,
        consulta: ' t ',
      );

      expect(servidor.ultimaPeticion!.queryParameters, {'vista': 'panel'});
    });

    test('sin encabezados usa un nombre genérico y total 0', () async {
      final (:repo, servidor: _) = crear();

      final archivo = await repo.exportar(
        vista: VistaExportacionPrestamos.historial,
      );

      expect(archivo.nombre, 'prestamos.xlsx');
      expect(archivo.total, 0);
    });

    test('marca el archivo como recortado si el total pasa el tope', () async {
      final (:repo, servidor: _) = crear(
        encabezados: {
          'x-total-resultados': ['${ArchivoPrestamos.maximoFilas + 1}'],
        },
      );

      final archivo = await repo.exportar(
        vista: VistaExportacionPrestamos.historial,
      );

      expect(archivo.recortado, isTrue);
    });

    test(
      'un error del servidor llega con su mensaje aunque se pidieran bytes',
      () async {
        final (:repo, servidor: _) = crear(
          estado: 400,
          bytes: utf8.encode(
            jsonEncode({
              'codigo': 'PETICION_INVALIDA',
              'mensaje': 'La petición tiene datos inválidos.',
            }),
          ),
        );

        await expectLater(
          repo.exportar(
            vista: VistaExportacionPrestamos.historial,
            consulta: 'x#',
          ),
          throwsA(
            isA<ErrorNegocio>()
                .having((e) => e.codigo, 'codigo', 'PETICION_INVALIDA')
                .having(
                  (e) => e.mensaje,
                  'mensaje',
                  'La petición tiene datos inválidos.',
                )
                .having((e) => e.estadoHttp, 'estadoHttp', 400),
          ),
        );
      },
    );
  });
}

// Responde bytes (el .xlsx) con los encabezados indicados, como GET /prestamos/exportar.
class _ServidorArchivoFalso implements HttpClientAdapter {
  _ServidorArchivoFalso({
    required this.estado,
    required this.bytes,
    required this.encabezados,
  });

  final int estado;
  final List<int> bytes;
  final Map<String, List<String>> encabezados;
  RequestOptions? ultimaPeticion;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    ultimaPeticion = options;
    return ResponseBody.fromBytes(bytes, estado, headers: encabezados);
  }

  @override
  void close({bool force = false}) {}
}
