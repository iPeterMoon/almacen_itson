import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/red/cliente_api.dart';
import 'prestamo.dart';
import 'prestamo_detalle.dart';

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
}

final proveedorPrestamosRepositorio = Provider<PrestamosRepositorio>(
  (ref) => PrestamosRepositorio(ref.watch(proveedorClienteApi)),
);
