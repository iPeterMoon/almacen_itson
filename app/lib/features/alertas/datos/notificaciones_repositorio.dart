import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/red/cliente_api.dart';
import 'notificacion.dart';

// Avisos del usuario (módulo Alertas del servidor). La base decide qué préstamo
// está vencido y crea el aviso una sola vez al día; la app solo los lee y los
// marca como leídos.
class NotificacionesRepositorio {
  const NotificacionesRepositorio(this._dio);

  final Dio _dio;

  /// GET /notificaciones: avisos no leídos y su conteo.
  Future<NotificacionesDelUsuario> listar() async {
    try {
      final respuesta = await _dio.get<Map<String, dynamic>>('/notificaciones');
      return NotificacionesDelUsuario.fromJson(respuesta.data!);
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }

  /// PATCH /notificaciones/leidas. Con [id] marca ese aviso; sin [id], todos.
  /// Devuelve cuántos avisos quedan sin leer, para actualizar el contador.
  Future<int> marcarLeidas({int? id}) async {
    try {
      final respuesta = await _dio.patch<Map<String, dynamic>>(
        '/notificaciones/leidas',
        data: {'id': ?id},
      );
      return (respuesta.data!['noLeidas'] as num).toInt();
    } on DioException catch (e) {
      throw ErrorNegocio.desdeDio(e);
    }
  }
}

final proveedorNotificacionesRepositorio = Provider<NotificacionesRepositorio>(
  (ref) => NotificacionesRepositorio(ref.watch(proveedorClienteApi)),
);
