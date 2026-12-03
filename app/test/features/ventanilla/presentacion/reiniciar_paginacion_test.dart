import 'package:almacen_itson/features/ventanilla/datos/modelos.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// HU8 · Corrección de AI-86 (y revisión de AI-63): las tablas de la boleta vuelven a
// la página 1 al avanzar o retroceder de paso, aunque no haya ninguna búsqueda
// escrita. Antes solo volvían a la 1 al cambiar la búsqueda o los filtros.

const _pedro = Solicitante(
  id: '1',
  nombre: 'Pedro',
  dependencia: 'SG',
  tipo: 'ITSON',
  zona: 'Taller',
);

const _taladro = ActivoCatalogo(
  codigo: 'TAL-001',
  equipo: 'Taladro',
  modelo: 'GBH 2-28',
  serie: 'SN-1',
  almacen: 'Mantenimiento',
  ubicacion: 'Estante 1',
);

void main() {
  late ProviderContainer contenedor;
  late EntregaController c;

  setUp(() {
    contenedor = ProviderContainer();
    addTearDown(contenedor.dispose);
    c = contenedor.read(entregaControllerProvider.notifier);
    c.seleccionarSolicitante(_pedro);
  });

  int pagina(NotifierProvider<Notifier<int>, int> proveedor) =>
      contenedor.read(proveedor);

  // Deja las tres tablas en páginas distintas de la 1, sin ninguna búsqueda escrita.
  void tablasEnOtraPagina() {
    contenedor.read(paginaSolicitantesProvider.notifier).set(2);
    contenedor.read(paginaMaterialesProvider.notifier).set(3);
    contenedor.read(paginaActivosProvider.notifier).set(4);
    expect(contenedor.read(consultaActivosProvider), '');
    expect(contenedor.read(filtroMaterialesProvider).consulta, '');
  }

  void expectTodasEnPagina1() {
    expect(pagina(paginaSolicitantesProvider), 1, reason: 'solicitantes');
    expect(pagina(paginaMaterialesProvider), 1, reason: 'materiales (AI-63)');
    expect(pagina(paginaActivosProvider), 1, reason: 'activos (AI-86)');
  }

  group('activos (AI-86)', () {
    test('al retroceder del paso de materiales vuelve a la página 1', () {
      c.avanzar();
      contenedor.read(paginaActivosProvider.notifier).set(3);

      c.retroceder();
      c.avanzar();

      expect(pagina(paginaActivosProvider), 1);
    });

    test('al avanzar a la revisión y volver, vuelve a la página 1', () {
      c
        ..avanzar()
        ..agregarActivo(_taladro);
      contenedor.read(paginaActivosProvider.notifier).set(3);

      c.avanzar();
      expect(contenedor.read(entregaControllerProvider).paso, 2);
      c.retroceder();

      expect(pagina(paginaActivosProvider), 1);
    });
  });

  group('materiales (AI-63)', () {
    test(
      'al retroceder y volver al paso de materiales vuelve a la página 1',
      () {
        c.avanzar();
        contenedor.read(paginaMaterialesProvider.notifier).set(2);

        c
          ..retroceder()
          ..avanzar();

        expect(pagina(paginaMaterialesProvider), 1);
      },
    );

    test(
      'los filtros de categoría se conservan, pero la página vuelve a la 1',
      () {
        c.avanzar();
        contenedor
            .read(filtroMaterialesProvider.notifier)
            .setCategoria('Líquido');
        contenedor.read(paginaMaterialesProvider.notifier).set(2);

        c.retroceder();

        expect(contenedor.read(filtroMaterialesProvider).categoria, 'Líquido');
        expect(pagina(paginaMaterialesProvider), 1);
      },
    );
  });

  group('todas las tablas', () {
    test('al avanzar de paso vuelven a la página 1', () {
      tablasEnOtraPagina();

      c.avanzar();

      expectTodasEnPagina1();
    });

    test('al retroceder de paso vuelven a la página 1', () {
      c.avanzar();
      tablasEnOtraPagina();

      c.retroceder();

      expectTodasEnPagina1();
    });

    test('al empezar una boleta nueva vuelven a la página 1', () {
      tablasEnOtraPagina();

      c.reiniciar();

      expectTodasEnPagina1();
    });

    test('dentro del mismo paso la página elegida se conserva', () {
      c.avanzar();
      contenedor.read(paginaMaterialesProvider.notifier).set(2);
      contenedor.read(paginaActivosProvider.notifier).set(3);

      c.agregarActivo(_taladro);

      expect(pagina(paginaMaterialesProvider), 2);
      expect(pagina(paginaActivosProvider), 3);
    });

    test('no avanzar (paso incompleto) no cambia la página', () {
      c
        ..deseleccionarSolicitante()
        ..avanzar(); // sin solicitante no puede avanzar
      contenedor.read(paginaSolicitantesProvider.notifier).set(2);

      c.avanzar();

      expect(contenedor.read(entregaControllerProvider).paso, 0);
      expect(pagina(paginaSolicitantesProvider), 2);
    });
  });
}
