import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ventanilla/presentacion/entrega_controlador.dart'
    show entregasTerminadasProvider;
import '../datos/prestamo.dart';
import '../datos/prestamos_repositorio.dart';

/// Texto del buscador "Buscar préstamo activo": filtra por código, equipo o
/// solicitante la tabla de préstamos activos y la sección "Equipo no devuelto".
class ConsultaPrestamosActivos extends Notifier<String> {
  @override
  String build() => '';

  void set(String texto) => state = texto.trim();
}

/// Se descarta junto con la pestaña (autoDispose): al volver, el buscador está vacío.
final consultaPrestamosActivosProvider =
    NotifierProvider.autoDispose<ConsultaPrestamosActivos, String>(
      ConsultaPrestamosActivos.new,
    );

/// true si hay una búsqueda que el servidor aplica (al menos 2 caracteres).
bool buscandoPrestamosActivos(String consulta) =>
    consulta.length >= minimoCaracteresBusquedaPrestamos;

/// HU10 E2: tabla "Préstamos activos" del Figma con los préstamos vigentes
/// ("Activo · Quedan X días"). Los próximos a vencer y los vencidos van en
/// "Equipo no devuelto" ([equipoNoDevueltoProvider]). Empieza en la página 1 y vuelve
/// a ella cada vez que cambia la búsqueda.
///
/// HU9 (recepción): al buscar (2 caracteres o más) la tabla usa
/// GET /prestamos/activos, que busca el préstamo a recibir por código, herramienta o
/// solicitante entre todos los activos (vigentes, por vencer y vencidos), cada uno
/// con su indicador ("Vencido · Retraso de X días" si aplica).
class PanelPrestamosControlador extends AsyncNotifier<PaginaPrestamos> {
  /// Filas por página: las del valor por defecto del servidor.
  static const porPagina = 8;

  int _pagina = 1;
  // Número de la última petición: las respuestas de peticiones anteriores se descartan.
  int _peticion = 0;

  PrestamosRepositorio get _repo => ref.read(proveedorPrestamosRepositorio);

  Future<PaginaPrestamos> _pedir(int pagina) {
    final consulta = ref.read(consultaPrestamosActivosProvider);
    if (buscandoPrestamosActivos(consulta)) {
      return _repo.activos(
        pagina: pagina,
        porPagina: porPagina,
        consulta: consulta,
      );
    }
    return _repo.panel(
      pagina: pagina,
      porPagina: porPagina,
      estado: SeguimientoPrestamo.vigente,
    );
  }

  @override
  Future<PaginaPrestamos> build() {
    // Al cambiar la búsqueda o terminar una entrega (que puede crear préstamos)
    // Riverpod vuelve a ejecutar build(): la tabla regresa a la página 1.
    ref.watch(consultaPrestamosActivosProvider);
    ref.watch(entregasTerminadasProvider);
    _pagina = 1;
    _peticion++;
    return _pedir(1);
  }

  Future<void> irAPagina(int pagina) async {
    _pagina = pagina;
    final peticion = ++_peticion;
    state = const AsyncLoading();
    final resultado = await AsyncValue.guard(() => _pedir(pagina));
    // Si mientras tanto se pidió otra página, esta respuesta ya no sirve.
    if (peticion == _peticion) state = resultado;
  }

  /// Vuelve a pedir la página actual (botón "Reintentar").
  Future<void> recargar() => irAPagina(_pagina);
}

/// Se descarta al salir de la pestaña o de la pantalla (autoDispose): al volver
/// empieza en la página 1 y sin búsqueda, igual que el buscador, que se ve vacío.
final panelPrestamosProvider =
    AsyncNotifierProvider.autoDispose<
      PanelPrestamosControlador,
      PaginaPrestamos
    >(PanelPrestamosControlador.new);

/// Préstamos de la sección "Equipo no devuelto" y cuántos hay en total.
typedef EquipoNoDevuelto = ({List<PrestamoResumen> prestamos, int total});

/// Préstamos por estado que se piden para "Equipo no devuelto" (máximo del servidor).
const maximoEquipoNoDevuelto = 50;

/// HU10 E1 y E3: sección "Equipo no devuelto" del Figma con los próximos a vencer
/// (amarillo, "Se entrega hoy") y los vencidos (rojo, "Retraso de X días"), con la
/// misma búsqueda que la tabla. El servidor filtra un estado por petición, así que se
/// piden los dos a la vez y se muestran primero los próximos a vencer.
final equipoNoDevueltoProvider = FutureProvider.autoDispose<EquipoNoDevuelto>((
  ref,
) async {
  final consulta = ref.watch(consultaPrestamosActivosProvider);
  ref.watch(entregasTerminadasProvider);
  final repo = ref.read(proveedorPrestamosRepositorio);
  Future<PaginaPrestamos> pedir(SeguimientoPrestamo estado) => repo.panel(
    pagina: 1,
    porPagina: maximoEquipoNoDevuelto,
    consulta: consulta,
    estado: estado,
  );
  final [proximos, vencidos] = await Future.wait([
    pedir(SeguimientoPrestamo.proximoAVencer),
    pedir(SeguimientoPrestamo.vencido),
  ]);
  return (
    prestamos: [...proximos.items, ...vencidos.items],
    total: proximos.total + vencidos.total,
  );
});
