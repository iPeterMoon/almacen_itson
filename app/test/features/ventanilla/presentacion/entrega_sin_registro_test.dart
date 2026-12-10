import 'dart:async';

import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/features/ventanilla/datos/modelos.dart';
import 'package:almacen_itson/features/ventanilla/datos/ventanilla_repositorio.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/dialogos/dialogo_agregar_material.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/ventanilla_entrega_page.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/widgets/paso_materiales.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/widgets/paso_solicitante.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/widgets/seleccion_activos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _taladro = ActivoCatalogo(
  codigo: 'TAL-001',
  equipo: 'Taladro',
  modelo: 'GBH 2-28',
  serie: 'SN-1',
  almacen: 'Mantenimiento',
  ubicacion: 'Estante 1',
  activoId: 3,
);

const _pinol = MaterialCatalogo(
  codigo: 'CD-123',
  concepto: 'Limpiador multiusos',
  alias: 'Pinol',
  categoria: 'Líquido',
  tipo: 'Servicios Generales',
  almacen: 'Dormitorios',
  ubicacion: 'Estante 2',
  existencia: 12,
  unidadBase: 'L',
  unidades: ['Litros', 'Galones'],
);

// El servidor responde que no alcanza la existencia.
class _SinExistencia extends VentanillaRepositorioSimulado {
  @override
  Future<AlertaRestriccion?> validarMaterial({
    Solicitante? solicitante,
    required MaterialCatalogo material,
    required double cantidad,
    required String unidad,
  }) async =>
      throw const ErrorNegocio('STOCK_INSUFICIENTE', 'No alcanza la existencia.');
}

// Las validaciones responden cuando la prueba lo decide.
class _RespuestaLenta extends VentanillaRepositorioSimulado {
  Completer<AlertaRestriccion?>? material;
  final activos = <Completer<ValidacionActivo>>[];

  @override
  Future<AlertaRestriccion?> validarMaterial({
    Solicitante? solicitante,
    required MaterialCatalogo material,
    required double cantidad,
    required String unidad,
  }) async =>
      this.material?.future;

  @override
  Future<ValidacionActivo> validarActivo({
    required ActivoCatalogo activo,
    Solicitante? solicitante,
  }) =>
      (activos..add(Completer())).last.future;
}

Solicitante _persona(String id) => Solicitante(
    id: id, nombre: 'Persona $id', dependencia: 'D', tipo: 'Interno', zona: 'Z');

Future<ProviderContainer> _mostrar(
  WidgetTester tester,
  Widget pantalla, {
  VentanillaRepositorio? repo,
}) async {
  tester.view.physicalSize = const Size(1200, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final c = ProviderContainer(
    overrides: [
      if (repo != null) ventanillaRepositorioProvider.overrideWithValue(repo),
    ],
  );
  addTearDown(c.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: MaterialApp(home: Scaffold(body: pantalla)),
  ));
  await tester.pumpAndSettle();
  return c;
}

void main() {
  group('solicitante sin registro', () {
    testWidgets('la pestaña Activos no abre y se explica por qué', (tester) async {
      final c = await _mostrar(tester, const PasoMateriales());
      c.read(entregaControllerProvider.notifier).usarSinRegistro(true);
      await tester.pumpAndSettle();

      expect(find.text(mensajeHerramientasSinRegistro), findsOneWidget);
      await tester.tap(find.text('Activos'));
      await tester.pumpAndSettle();
      expect(find.byType(SeleccionActivos), findsNothing);
    });

    testWidgets('con personal registrado la pestaña abre sin aviso', (tester) async {
      await _mostrar(tester, const PasoMateriales());

      expect(find.text(mensajeHerramientasSinRegistro), findsNothing);
      await tester.tap(find.text('Activos'));
      await tester.pumpAndSettle();
      expect(find.byType(SeleccionActivos), findsOneWidget);
    });

    test('no se puede agregar una herramienta', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final control = c.read(entregaControllerProvider.notifier)..usarSinRegistro(true);

      control.agregarActivo(_taladro);
      await control.validarYAgregarActivo(_taladro);

      expect(c.read(entregaControllerProvider).activos, isEmpty);
    });

    testWidgets('al cambiar a sin registro se quitan las herramientas ya elegidas',
        (tester) async {
      final c = await _mostrar(tester, const VentanillaEntregaPage());
      c.read(entregaControllerProvider.notifier)
        ..agregarActivo(_taladro)
        ..usarSinRegistro(true)
        ..setNombreSinRegistro('Visitante')
        ..setUnidadSinRegistro('Centro');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();

      expect(c.read(entregaControllerProvider).activos, isEmpty);
      expect(c.read(entregaControllerProvider).paso, 1);
      expect(find.textContaining('Se quitaron las herramientas'), findsOneWidget);
    });
  });

  group('al revalidar los materiales', () {
    // Paso 1 con un material y una herramienta, y la revalidación en espera.
    Future<(ProviderContainer, _RespuestaLenta)> revalidando(WidgetTester tester) async {
      final repo = _RespuestaLenta();
      final c = await _mostrar(tester, const VentanillaEntregaPage(), repo: repo);
      final control = c.read(entregaControllerProvider.notifier);
      await control.agregarMaterial(material: _pinol, cantidad: 1, unidad: 'Litros');
      control
        ..agregarActivo(_taladro)
        ..usarSinRegistro(true)
        ..setNombreSinRegistro('Visitante')
        ..setUnidadSinRegistro('Centro');
      await tester.pumpAndSettle();
      repo.material = Completer();
      await tester.tap(find.text('Siguiente'));
      await tester.pump();
      return (c, repo);
    }

    testWidgets('si falla, no se pierden las herramientas', (tester) async {
      final (c, repo) = await revalidando(tester);
      repo.material!.completeError(const ErrorNegocio('SIN_CONEXION', 'Sin conexión.'));
      await tester.pumpAndSettle();

      expect(c.read(entregaControllerProvider).paso, 0);
      expect(c.read(entregaControllerProvider).activos, hasLength(1));
      expect(find.textContaining('Se quitaron las herramientas'), findsNothing);
    });

    testWidgets('si termina bien, se quitan al avanzar', (tester) async {
      final (c, repo) = await revalidando(tester);
      expect(c.read(entregaControllerProvider).activos, hasLength(1));
      repo.material!.complete(null);
      await tester.pumpAndSettle();

      expect(c.read(entregaControllerProvider).paso, 1);
      expect(c.read(entregaControllerProvider).activos, isEmpty);
    });

    testWidgets('mientras espera no se edita el paso 1', (tester) async {
      final (_, repo) = await revalidando(tester);
      expect(find.byType(PasoSolicitante).hitTestable(), findsNothing);
      repo.material!.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(PasoMateriales).hitTestable(), findsOneWidget);
    });

    testWidgets('si se cierra la pantalla, no avanza la boleta siguiente', (tester) async {
      final (c, repo) = await revalidando(tester);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: c, child: const MaterialApp(home: SizedBox())));
      c.read(entregaControllerProvider.notifier)
        ..reiniciar()
        ..seleccionarSolicitante(_persona('1'));
      repo.material!.complete(null);
      await tester.pumpAndSettle();

      expect(c.read(entregaControllerProvider).paso, 0);
    });
  });

  group('respuesta tardía al agregar una herramienta', () {
    late _RespuestaLenta repo;
    late ProviderContainer c;
    late EntregaController control;
    EntregaState estado() => c.read(entregaControllerProvider);
    const prestable = ValidacionActivo(
        activo: _taladro, prestable: true, solicitanteConVencido: true);

    setUp(() {
      repo = _RespuestaLenta();
      c = ProviderContainer(
          overrides: [ventanillaRepositorioProvider.overrideWithValue(repo)]);
      addTearDown(c.dispose);
      control = c.read(entregaControllerProvider.notifier)
        ..seleccionarSolicitante(_persona('1'));
    });

    test('con el mismo solicitante se agrega', () async {
      final f = control.validarYAgregarActivo(_taladro);
      repo.activos.single.complete(prestable);
      await f;
      expect(estado().activos, hasLength(1));
      expect(estado().validandoActivo, isNull);
    });

    test('se descarta si se cambió a sin registro', () async {
      final f = control.validarYAgregarActivo(_taladro);
      control.usarSinRegistro(true);
      repo.activos.single.complete(prestable);
      expect(await f, isNull);
      expect(estado().activos, isEmpty);
    });

    test('se descarta si cambió el solicitante, y se puede volver a agregar', () async {
      final f = control.validarYAgregarActivo(_taladro);
      control.seleccionarSolicitante(_persona('2'));
      repo.activos.single.complete(prestable);
      expect(await f, isNull);
      expect(estado().activos, isEmpty);
      expect(estado().solicitanteConVencido, isFalse);
      expect(estado().validandoActivo, isNull);
    });

    test('se descarta en otra boleta, sin apagar su indicador de carga', () async {
      final vieja = control.validarYAgregarActivo(_taladro);
      control
        ..reiniciar()
        ..seleccionarSolicitante(_persona('1'));
      final nueva = control.validarYAgregarActivo(_taladro);
      repo.activos.first.complete(prestable);
      expect(await vieja, isNull);
      expect(estado().activos, isEmpty);
      expect(estado().validandoActivo, _taladro.codigo);

      repo.activos.last.complete(prestable);
      await nueva;
      expect(estado().activos, hasLength(1));
    });

    test('un error de otra boleta no se muestra', () async {
      for (final error in [const ErrorNegocio('X', 'x'), Exception('red')]) {
        final f = control.validarYAgregarActivo(_taladro);
        control
          ..reiniciar()
          ..seleccionarSolicitante(_persona('1'));
        repo.activos.last.completeError(error);
        expect(await f, isNull);
      }
    });
  });

  group('error de existencia en "Agregar Material"', () {
    Future<void> conError(WidgetTester tester) async {
      await _mostrar(tester, const DialogoAgregarMaterial(material: _pinol),
          repo: _SinExistencia());
      await tester.tap(find.text('Agregar'));
      await tester.pumpAndSettle();
      expect(find.text('No alcanza la existencia.'), findsOneWidget);
    }

    testWidgets('se quita al escribir otra cantidad', (tester) async {
      await conError(tester);
      await tester.enterText(find.byType(TextFormField), '2');
      await tester.pumpAndSettle();
      expect(find.text('No alcanza la existencia.'), findsNothing);
    });

    testWidgets('se quita con el botón de aumentar', (tester) async {
      await conError(tester);
      await tester.tap(find.byTooltip('Aumentar'));
      await tester.pumpAndSettle();
      expect(find.text('No alcanza la existencia.'), findsNothing);
      expect(find.text('2'), findsOneWidget);
    });
  });
}
