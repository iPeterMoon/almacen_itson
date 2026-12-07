import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/red/cliente_api.dart';
import 'devolucion.dart';
import 'prestamo.dart';
import 'prestamo_detalle.dart';
import 'robo_extravio.dart';

/// Caracteres mínimos que el servidor acepta en `q` del historial (MinLength(2)).
/// Con menos no se manda: se ve el historial completo.
const minimoCaracteresBusquedaPrestamos = 2;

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
}

final proveedorPrestamosRepositorio = Provider<PrestamosRepositorio>(
  (ref) => PrestamosRepositorio(ref.watch(proveedorClienteApi)),
);
