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

  // Cada recarga y cada cambio local toma un número nuevo. Una recarga solo se
  // aplica si nadie cambió la lista mientras esperaba: así una respuesta vieja
  // no devuelve un aviso que el usuario acaba de marcar como leído.
  int _ultimoCambio = 0;
  // Cambia en cada build() (inicio o cierre de sesión, cambio de usuario): lo
  // que se pidió con la sesión anterior ya no se escribe en el estado.
  int _sesion = 0;

  /// true si después de esperar al servidor ya no se debe tocar el estado.
  bool _caduco(int sesion) => !ref.mounted || sesion != _sesion;

  @override
  Future<NotificacionesDelUsuario> build() async {
    ++_sesion;
    final usuarioId =
        ref.watch(controladorSesionProvider.select((s) => s.value?.usuario.id));
    if (usuarioId == null) return NotificacionesDelUsuario.vacio;
    return _repo.listar();
  }

  /// Vuelve a pedir los avisos (al abrir la lista o con "Reintentar"). No pasa
  /// por "cargando": la lista actual se queda visible hasta que llega la nueva.
  Future<void> recargar() async {
    if (ref.read(controladorSesionProvider).value == null) return;
    final sesion = _sesion;
    final cambio = ++_ultimoCambio;
    final nuevo = await AsyncValue.guard(_repo.listar);
    if (_caduco(sesion) || cambio != _ultimoCambio) return;
    state = nuevo;
  }

  /// Marca un aviso como leído y lo quita de la lista. Si el servidor falla,
  /// la lista no cambia y el error se propaga para que la pantalla lo muestre.
  Future<void> marcarLeida(Notificacion aviso) async {
    final sesion = _sesion;
    ++_ultimoCambio;
    final restantes = await _repo.marcarLeidas(id: aviso.id);
    if (_caduco(sesion)) return;
    ++_ultimoCambio;
    final actual = state.value ?? NotificacionesDelUsuario.vacio;
    final lista = actual.notificaciones.where((n) => n.id != aviso.id).toList();
    state = AsyncData(NotificacionesDelUsuario(notificaciones: lista, noLeidas: restantes));
  }

  /// Marca todos los avisos como leídos.
  Future<void> marcarTodas() async {
    final sesion = _sesion;
    ++_ultimoCambio;
    final restantes = await _repo.marcarLeidas();
    if (_caduco(sesion)) return;
    ++_ultimoCambio;
    // Si mientras tanto llegó otro aviso, el servidor lo cuenta: se recarga la
    // lista para mostrarlo en lugar de dejar el contador sin avisos visibles.
    if (restantes > 0) return recargar();
    state = const AsyncData(NotificacionesDelUsuario.vacio);
  }
}

final notificacionesProvider =
    AsyncNotifierProvider<NotificacionesControlador, NotificacionesDelUsuario>(
        NotificacionesControlador.new);
