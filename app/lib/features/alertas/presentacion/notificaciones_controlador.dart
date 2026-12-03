import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../autenticacion/presentacion/sesion_controlador.dart';
import '../datos/notificacion.dart';
import '../datos/notificaciones_repositorio.dart';

/// HU10 E4: avisos no leídos del usuario para la campana del encabezado.
///
/// Se consultan al iniciar sesión (y al cambiar de usuario): build() depende del
/// id del usuario en sesión. Sin sesión no se llama al servidor.
class NotificacionesControlador extends AsyncNotifier<NotificacionesDelUsuario> {
  NotificacionesRepositorio get _repo => ref.read(proveedorNotificacionesRepositorio);

  @override
  Future<NotificacionesDelUsuario> build() async {
    final usuarioId =
        ref.watch(controladorSesionProvider.select((s) => s.value?.usuario.id));
    if (usuarioId == null) return NotificacionesDelUsuario.vacio;
    return _repo.listar();
  }

  /// Vuelve a pedir los avisos (al abrir la lista o con "Reintentar"). No pasa
  /// por "cargando": la lista actual se queda visible hasta que llega la nueva.
  Future<void> recargar() async {
    state = await AsyncValue.guard(_repo.listar);
  }

  /// Marca un aviso como leído y lo quita de la lista. Si el servidor falla,
  /// la lista no cambia y el error se propaga para que la pantalla lo muestre.
  Future<void> marcarLeida(Notificacion aviso) async {
    final restantes = await _repo.marcarLeidas(id: aviso.id);
    final actual = state.value ?? NotificacionesDelUsuario.vacio;
    final lista = actual.notificaciones.where((n) => n.id != aviso.id).toList();
    state = AsyncData(NotificacionesDelUsuario(notificaciones: lista, noLeidas: restantes));
  }

  /// Marca todos los avisos como leídos.
  Future<void> marcarTodas() async {
    final restantes = await _repo.marcarLeidas();
    // Si mientras tanto llegó otro aviso, el servidor lo cuenta: se recarga la
    // lista para mostrarlo en lugar de dejar el contador sin avisos visibles.
    if (restantes > 0) return recargar();
    state = const AsyncData(NotificacionesDelUsuario.vacio);
  }
}

final notificacionesProvider =
    AsyncNotifierProvider<NotificacionesControlador, NotificacionesDelUsuario>(
        NotificacionesControlador.new);
