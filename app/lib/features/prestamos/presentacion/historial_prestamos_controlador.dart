import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ventanilla/presentacion/entrega_controlador.dart'
    show entregasTerminadasProvider;
import '../datos/prestamo.dart';
import '../datos/prestamos_repositorio.dart';

/// HU10 E5: pestaña "Historial de préstamos" con los últimos préstamos y la búsqueda
/// por código, equipo o solicitante. Buscar siempre vuelve a la página 1.
class HistorialPrestamosControlador extends AsyncNotifier<PaginaPrestamos> {
  /// Filas por página: las que muestra el Figma ("Mostrando 12 de 40 registros").
  static const porPagina = 12;

  int _pagina = 1;
  String _consulta = '';
  // Número de la última petición: las respuestas de peticiones anteriores se descartan.
  int _peticion = 0;

  /// Texto con el que se pidió la página actual.
  String get consulta => _consulta;

  /// true si la página actual está filtrada. Con menos de
  /// [minimoCaracteresBusquedaPrestamos] caracteres se ve el historial completo.
  bool get buscando => _consulta.length >= minimoCaracteresBusquedaPrestamos;

  PrestamosRepositorio get _repo => ref.read(proveedorPrestamosRepositorio);

  Future<PaginaPrestamos> _pedir(int pagina) => _repo.historial(
    pagina: pagina,
    porPagina: porPagina,
    consulta: _consulta,
  );

  @override
  Future<PaginaPrestamos> build() {
    // Una boleta con herramientas crea préstamos: al terminarla se recarga el historial.
    ref.watch(entregasTerminadasProvider);
    _pagina = 1;
    _peticion++;
    return _pedir(1);
  }

  /// Filtra por código, equipo o solicitante y vuelve a la página 1.
  /// Texto vacío: historial completo.
  Future<void> buscar(String texto) {
    _consulta = texto.trim();
    return irAPagina(1);
  }

  Future<void> irAPagina(int pagina) async {
    _pagina = pagina;
    final peticion = ++_peticion;
    state = const AsyncLoading();
    final resultado = await AsyncValue.guard(() => _pedir(pagina));
    // Si mientras tanto se pidió otra página u otra búsqueda, esta respuesta ya no sirve.
    if (peticion == _peticion) state = resultado;
  }

  /// Vuelve a pedir la página actual (botón "Reintentar").
  Future<void> recargar() => irAPagina(_pagina);
}

/// Se descarta al salir de la pestaña o de la pantalla (autoDispose): al volver
/// empieza en la página 1 y sin búsqueda, igual que el buscador, que se ve vacío.
final historialPrestamosProvider =
    AsyncNotifierProvider.autoDispose<
      HistorialPrestamosControlador,
      PaginaPrestamos
    >(HistorialPrestamosControlador.new);
