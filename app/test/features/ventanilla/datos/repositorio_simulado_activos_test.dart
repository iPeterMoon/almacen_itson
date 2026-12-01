import 'package:almacen_itson/features/ventanilla/datos/modelos.dart';
import 'package:almacen_itson/features/ventanilla/datos/ventanilla_repositorio.dart';
import 'package:flutter_test/flutter_test.dart';

// AI-44 · El repositorio simulado (para trabajar sin servidor) aplica la misma regla
// que el servidor con soloVigentes: el buscador de la boleta solo muestra activos
// disponibles o en préstamo. Sus datos incluyen uno en reparación (912400) y uno con
// robo/extravío (912401) para comprobarlo.
void main() {
  final repo = VentanillaRepositorioSimulado();

  Future<List<ActivoCatalogo>> buscarTodos(String consulta) async =>
      (await repo.buscarActivos(consulta, porPagina: 50)).items;

  test('sin texto solo lista activos disponibles o en préstamo', () async {
    final activos = await buscarTodos('');

    expect(activos, isNotEmpty);
    expect(activos.map((a) => a.estado).toSet(), {
      estadoActivoDisponible,
      estadoActivoEnPrestamo,
    });
  });

  test('el total cuenta solo los vigentes, no los fuera de uso', () async {
    final pagina = await repo.buscarActivos('', porPagina: 50);

    expect(pagina.total, pagina.items.length);
  });

  test('un activo en reparación no sale ni buscándolo por su código', () async {
    expect(await buscarTodos('912400'), isEmpty);
  });

  test(
    'un activo con robo/extravío no sale ni buscándolo por su nombre',
    () async {
      expect(await buscarTodos('Sierra circular'), isEmpty);
    },
  );

  test('un activo en préstamo sí sale, pero no es seleccionable', () async {
    final activos = await buscarTodos('912394');

    expect(activos.single.estado, estadoActivoEnPrestamo);
    expect(activos.single.disponible, isFalse);
  });
}
