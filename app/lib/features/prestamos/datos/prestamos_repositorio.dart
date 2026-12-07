import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/archivos/nombre_archivo.dart';
import '../../../core/errores/error_negocio.dart';
import '../../../core/red/cliente_api.dart';
import 'devolucion.dart';
import 'prestamo.dart';
import 'prestamo_detalle.dart';
import 'robo_extravio.dart';

/// Caracteres mínimos que el servidor acepta en `q` del historial (MinLength(2)).
/// Con menos no se manda: se ve el historial completo.
const minimoCaracteresBusquedaPrestamos = 2;

/// Pantalla desde la que se exporta (parámetro `vista` de GET /prestamos/exportar):
/// el panel exporta solo los préstamos activos y el historial, también los
/// devueltos y los de robo o extravío.
enum VistaExportacionPrestamos {
  panel('panel'),
  historial('historial');

  const VistaExportacionPrestamos(this.api);
  final String api;
}

/// Excel de préstamos (HU10, AI-118) tal como lo genera GET /prestamos/exportar.
class ArchivoPrestamos {
  const ArchivoPrestamos({
    required this.nombre,
    required this.bytes,
    required this.total,
  });

  /// Filas máximas que trae el archivo (LIMITE_EXPORTACION_PRESTAMOS en el servidor).
  static const maximoFilas = 1000;

  /// Nombre si el servidor no manda Content-Disposition.
  static const nombrePorDefecto = 'prestamos.xlsx';

  /// Nombre sugerido por el servidor, por ejemplo "prestamos-2026-12-06.xlsx".
  final String nombre;
  final Uint8List bytes;

  /// Préstamos que cumplen el filtro (encabezado X-Total-Resultados); puede ser
  /// mayor que las filas del archivo.
  final int total;

  /// true si el archivo se cortó en [maximoFilas] y no trae todos los préstamos.
  bool get recortado => total > maximoFilas;
}

/// Único punto de la app que consulta el panel y el historial de préstamos (HU10).
/// El servidor ya limita los préstamos a los campus del usuario y los ordena del más
/// reciente al más antiguo; sin coincidencias responde 200 con datos [] y total 0.
class PrestamosRepositorio {
  const PrestamosRepositorio(this._dio);

  final Dio _dio;

  /// Panel de préstamos activos (GET /prestamos): los no devueltos ni reportados.
  /// [consulta] busca por código, equipo o solicitante; con menos de
  /// [minimoCaracteresBusquedaPrestamos] caracteres no se manda `q`.
  /// [estado] null = los tres estados; [trabajadorId] null = todos los custodios.
  /// La respuesta trae los `conteos`.
  Future<PaginaPrestamos> panel({
    required int pagina,
    required int porPagina,
    String consulta = '',
    SeguimientoPrestamo? estado,
    int? trabajadorId,
  }) async {
    final texto = consulta.trim();
    try {
      final respuesta = await _dio.get<Map<String, dynamic>>(
        '/prestamos',
        queryParameters: {
          if (texto.length >= minimoCaracteresBusquedaPrestamos) 'q': texto,
          if (estado != null) 'estado': estado.api,
          'trabajadorId': ?trabajadorId,
          'pagina': pagina,
          'porPagina': porPagina,
        },
      );
      return PaginaPrestamos.fromJson(
        respuesta.data!,
        pagina: pagina,
        porPagina: porPagina,
      );
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// Detalle de un préstamo (GET /prestamos/:id): activo, solicitante, fechas,
  /// seguimiento, cumplimiento y, si está cerrado, `devolucion` o `reporteRobo`.
  /// 404 `PRESTAMO_NO_EXISTE`. La app no reimplementa reglas: solo muestra lo que manda el servidor.
  Future<PrestamoDetalle> obtener(int id) async {
    try {
      final respuesta = await _dio.get<Map<String, dynamic>>('/prestamos/$id');
      return PrestamoDetalle.fromJson(respuesta.data ?? const {});
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// Registra la devolución de un préstamo (POST /prestamos/:id/devolucion, HU9).
  /// El servidor genera el folio DEV-, calcula los días de retraso, cierra el
  /// préstamo y deja el activo DISPONIBLE o EN_REPARACION. Errores que se muestran
  /// tal cual: 409 PRESTAMO_CERRADO, 404 PRESTAMO_NO_EXISTE, 422 FIRMA_INVALIDA, 400.
  Future<ResultadoDevolucion> registrarDevolucion(
    int prestamoId,
    SolicitudDevolucion solicitud,
  ) async {
    try {
      final respuesta = await _dio.post<Map<String, dynamic>>(
        '/prestamos/$prestamoId/devolucion',
        data: solicitud.toJson(),
      );
      return ResultadoDevolucion.fromJson(respuesta.data ?? const {});
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// Reporta el robo o extravío de un préstamo (POST /prestamos/:id/robo-extravio,
  /// HU9 E4) con la declaración y los datos del incidente. La base cierra el
  /// préstamo, deja el activo en ROBO_EXTRAVIO y genera el folio ROB-AAAA-NNNN, que
  /// es lo que se devuelve. Errores que se muestran tal cual: 409 PRESTAMO_CERRADO,
  /// 404 PRESTAMO_NO_EXISTE, 422 FECHA_INCIDENTE_INVALIDA, 400 datos inválidos.
  Future<String> reportarRoboExtravio(
    int prestamoId,
    DeclaracionRoboExtravio declaracion,
  ) async {
    try {
      final respuesta = await _dio.post<Map<String, dynamic>>(
        '/prestamos/$prestamoId/robo-extravio',
        data: declaracion.toJson(),
      );
      return respuesta.data?['folio'] as String? ?? '';
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// Historial de préstamos (GET /prestamos/historial): activos, devueltos y
  /// robo/extravío. [consulta] busca por código, equipo o solicitante; con menos de
  /// [minimoCaracteresBusquedaPrestamos] caracteres no se manda `q`.
  Future<PaginaPrestamos> historial({
    required int pagina,
    required int porPagina,
    String consulta = '',
  }) async {
    final texto = consulta.trim();
    try {
      final respuesta = await _dio.get<Map<String, dynamic>>(
        '/prestamos/historial',
        queryParameters: {
          if (texto.length >= minimoCaracteresBusquedaPrestamos) 'q': texto,
          'pagina': pagina,
          'porPagina': porPagina,
        },
      );
      return PaginaPrestamos.fromJson(
        respuesta.data!,
        pagina: pagina,
        porPagina: porPagina,
      );
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// Préstamos activos para recibir (GET /prestamos/activos, HU9): vigentes, por
  /// vencer y vencidos de los campus del usuario. [consulta] busca por código del
  /// activo, herramienta o solicitante; con menos de
  /// [minimoCaracteresBusquedaPrestamos] caracteres no se manda `q`. Cada préstamo
  /// trae custodio, herramienta, fechas y los días de retraso al día de hoy.
  Future<PaginaPrestamos> activos({
    required int pagina,
    required int porPagina,
    String consulta = '',
  }) async {
    final texto = consulta.trim();
    try {
      final respuesta = await _dio.get<Map<String, dynamic>>(
        '/prestamos/activos',
        queryParameters: {
          if (texto.length >= minimoCaracteresBusquedaPrestamos) 'q': texto,
          'pagina': pagina,
          'porPagina': porPagina,
        },
      );
      return PaginaPrestamos.fromJson(
        respuesta.data!,
        pagina: pagina,
        porPagina: porPagina,
      );
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// Descarga en Excel los préstamos de la pantalla [vista] con sus mismos filtros
  /// (GET /prestamos/exportar), sin paginar. [consulta] con menos de
  /// [minimoCaracteresBusquedaPrestamos] caracteres no se manda; [estado] y
  /// [trabajadorId] null = sin ese filtro.
  Future<ArchivoPrestamos> exportar({
    required VistaExportacionPrestamos vista,
    String consulta = '',
    SeguimientoPrestamo? estado,
    int? trabajadorId,
  }) async {
    final texto = consulta.trim();
    try {
      final respuesta = await _dio.get<List<int>>(
        '/prestamos/exportar',
        queryParameters: {
          'vista': vista.api,
          if (texto.length >= minimoCaracteresBusquedaPrestamos) 'q': texto,
          if (estado != null) 'estado': estado.api,
          'trabajadorId': ?trabajadorId,
        },
        options: Options(responseType: ResponseType.bytes),
      );
      return ArchivoPrestamos(
        nombre: nombreEnContentDisposition(
          respuesta.headers.value('content-disposition'),
          porDefecto: ArchivoPrestamos.nombrePorDefecto,
        ),
        bytes: Uint8List.fromList(respuesta.data ?? const []),
        total:
            int.tryParse(respuesta.headers.value('x-total-resultados') ?? '') ??
            0,
      );
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDescarga(e);
    }
  }
}

final proveedorPrestamosRepositorio = Provider<PrestamosRepositorio>(
  (ref) => PrestamosRepositorio(ref.watch(proveedorClienteApi)),
);
