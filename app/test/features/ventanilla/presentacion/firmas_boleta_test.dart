import 'dart:typed_data';

import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/features/ventanilla/datos/modelos.dart';
import 'package:almacen_itson/features/ventanilla/datos/ventanilla_repositorio.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/entrega_controlador.dart';
import 'package:almacen_itson/features/ventanilla/presentacion/widgets/paso_confirmacion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:signature/signature.dart';

// HU6 · Corrección de AI-32: regresar con "Atrás" no borra las firmas. Solo se
// borran si cambian los materiales o equipos de la boleta (o quién recibe, en el
// caso de la firma de quien recibe).

const _pedro = Solicitante(
  id: '1',
  nombre: 'Pedro Luna',
  dependencia: 'Servicios Generales',
  tipo: 'ITSON',
  zona: 'Taller',
);

const _ana = Solicitante(
  id: '2',
  nombre: 'Ana Soto',
  dependencia: 'Mantenimiento',
  tipo: 'ITSON',
  zona: 'Biblioteca',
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

const _cloro = MaterialCatalogo(
  codigo: 'CD-125',
  concepto: 'Cloro',
  alias: 'Hipoclorito',
  categoria: 'Líquido',
  tipo: 'Servicios Generales',
  almacen: 'Dormitorios',
  ubicacion: '-',
  existencia: 18,
  unidadBase: 'L',
  unidades: ['Litros'],
);

const _taladro = ActivoCatalogo(
  codigo: 'TAL-001',
  equipo: 'Taladro',
  modelo: 'GBH 2-28',
  serie: 'SN-1',
  almacen: 'Mantenimiento',
  ubicacion: 'Estante 1',
  activoId: 3,
);

const _sierra = ActivoCatalogo(
  codigo: 'SIE-002',
  equipo: 'Sierra circular',
  modelo: 'GKS 190',
  serie: 'SN-2',
  almacen: 'Mantenimiento',
  ubicacion: 'Estante 2',
  activoId: 4,
);

const _motivo = MotivoExcepcion(motivo: 'Urgencia');

final _pngEntrega = Uint8List.fromList([1, 2, 3]);
final _pngRecibe = Uint8List.fromList([4, 5, 6]);

// Al confirmar, el servidor responde que solo hay 1 L de Pinol (Escenario 6).
class _SinExistencia extends VentanillaRepositorioSimulado {
  @override
  Future<ResumenEntrega> registrarEntrega(SolicitudEntrega solicitud) async =>
      throw const ErrorNegocio(
        'STOCK_INSUFICIENTE',
        'Existencia insuficiente de Limpiador multiusos.',
        datos: {
          'codigo': 'CD-123',
          'nombre': 'Limpiador multiusos',
          'solicitado': 2,
          'disponible': 1,
          'unidad': 'Litros',
        },
      );
}

List<Point> _trazo(double x) => [
  Point(Offset(x, 10), PointType.tap, 1),
  Point(Offset(x + 20, 30), PointType.move, 1),
];

void main() {
  late ProviderContainer contenedor;

  setUp(() {
    contenedor = ProviderContainer();
    addTearDown(contenedor.dispose);
  });

  EntregaController c() => contenedor.read(entregaControllerProvider.notifier);
  EntregaState estado() => contenedor.read(entregaControllerProvider);

  // Boleta con Pedro, 2 L de Pinol y un taladro, firmada en el paso de confirmación.
  void boletaFirmada() {
    c()
      ..seleccionarSolicitante(_pedro)
      ..avanzar()
      ..agregarMaterialConMotivo(
        material: _pinol,
        cantidad: 2,
        unidad: 'Litros',
        motivoExcepcion: _motivo,
      )
      ..agregarActivo(_taladro)
      ..avanzar()
      ..marcarTodo(true)
      ..avanzar()
      ..setFirmaEntrega(_pngEntrega, _trazo(0))
      ..setFirmaRecibe(_pngRecibe, _trazo(50));
    expect(estado().paso, 3);
    expect(estado().puedeConfirmar, isTrue);
  }

  void expectFirmasConservadas() {
    expect(estado().firmaEntrega, _pngEntrega);
    expect(estado().firmaRecibe, _pngRecibe);
    expect(estado().trazosEntrega, hasLength(2));
    expect(estado().trazosRecibe, hasLength(2));
  }

  void expectSinFirmas() {
    expect(estado().firmaEntrega, isNull);
    expect(estado().firmaRecibe, isNull);
    expect(estado().trazosEntrega, isEmpty);
    expect(estado().trazosRecibe, isEmpty);
    expect(estado().puedeConfirmar, isFalse);
  }

  group('regresar sin cambios conserva las firmas', () {
    test('"Atrás" desde la confirmación a la revisión', () {
      boletaFirmada();

      c().retroceder();

      expect(estado().paso, 2);
      expectFirmasConservadas();
    });

    test('ir hasta el solicitante y volver a la confirmación', () {
      boletaFirmada();

      c()
        ..retroceder()
        ..retroceder()
        ..retroceder()
        ..avanzar()
        ..avanzar()
        ..avanzar();

      expect(estado().paso, 3);
      expectFirmasConservadas();
      expect(estado().puedeConfirmar, isTrue);
    });

    test('marcar como entregado lo que ya estaba marcado no las borra', () {
      boletaFirmada();
      c().retroceder();

      // Las listas se copian, pero el contenido es el mismo que se firmó.
      c().marcarTodo(true);

      expectFirmasConservadas();
    });

    test(
      'desmarcar y volver a marcar sí las borra: hubo un cambio intermedio',
      () {
        boletaFirmada();
        c().retroceder();

        c()
          ..marcarTodo(false)
          ..marcarTodo(true);

        expectSinFirmas();
      },
    );

    test('cambiar datos que no se firman (autorizó, número de solicitud) no las borra', () {
      boletaFirmada();
      c().retroceder();

      c()
        ..setAutorizoNombre('Supervisor externo')
        ..setNumeroSolicitud('SOL-99');

      expectFirmasConservadas();
    });

    test('ver la tabla de equipos y quitar la búsqueda no las borra', () {
      boletaFirmada();
      c()
        ..retroceder()
        ..retroceder();

      contenedor.read(consultaActivosProvider.notifier).set('tal');
      c().agregarActivo(_taladro); // ya estaba: no cambia la boleta

      expectFirmasConservadas();
    });
  });

  group('cambiar los materiales borra las dos firmas', () {
    setUp(() {
      boletaFirmada();
      c()
        ..retroceder()
        ..retroceder();
      expect(estado().paso, 1);
    });

    test('agregar un material', () {
      c().agregarMaterialConMotivo(
        material: _cloro,
        cantidad: 1,
        unidad: 'Litros',
        motivoExcepcion: _motivo,
      );
      expectSinFirmas();
    });

    test('quitar un material', () {
      c().quitarMaterial('CD-123');
      expectSinFirmas();
    });

    test('cambiar la cantidad', () async {
      await c().cambiarCantidad('CD-123', 1);
      expectSinFirmas();
    });

    test('cambiar la unidad', () {
      c().cambiarUnidad('CD-123', 'Galones');
      expectSinFirmas();
    });

    test('cambiar el motivo de la excepción', () {
      c().establecerMotivoExcepcion(
        'CD-123',
        const MotivoExcepcion(motivo: 'Otro'),
      );
      expectSinFirmas();
    });

    test('comentar un material en la revisión', () {
      c()
        ..avanzar()
        ..comentarMaterial('CD-123', 'Entregar en bodega');
      expectSinFirmas();
    });

    test('desmarcar un material como entregado', () {
      c()
        ..avanzar()
        ..marcarMaterial('CD-123', false);
      expectSinFirmas();
    });
  });

  group('cambiar los equipos borra las dos firmas', () {
    setUp(() {
      boletaFirmada();
      c()
        ..retroceder()
        ..retroceder();
    });

    test('agregar un equipo', () {
      c().agregarActivo(_sierra);
      expectSinFirmas();
    });

    test('quitar un equipo', () {
      c().quitarActivo('TAL-001');
      expectSinFirmas();
    });

    test('cambiar los días de préstamo', () {
      c().cambiarDias('TAL-001', 3);
      expectSinFirmas();
    });

    test('poner los mismos días no las borra', () {
      c().cambiarDias('TAL-001', 1);
      expectFirmasConservadas();
    });

    test('comentar un equipo en la revisión', () {
      c()
        ..avanzar()
        ..comentarActivo('TAL-001', 'Con estuche');
      expectSinFirmas();
    });
  });

  group('cambiar quién recibe', () {
    setUp(() {
      boletaFirmada();
      c()
        ..retroceder()
        ..retroceder()
        ..retroceder();
      expect(estado().paso, 0);
    });

    test('otro solicitante borra solo la firma de quien recibe', () {
      c().seleccionarSolicitante(_ana);

      expect(estado().firmaRecibe, isNull);
      expect(estado().trazosRecibe, isEmpty);
      expect(estado().firmaEntrega, _pngEntrega);
      expect(estado().trazosEntrega, hasLength(2));
    });

    test('volver a elegir al mismo solicitante no la borra', () {
      c().seleccionarSolicitante(_pedro);
      expectFirmasConservadas();
    });

    test(
      'pasar a un solicitante sin registro borra la firma de quien recibe',
      () {
        c()
          ..usarSinRegistro(true)
          ..setNombreSinRegistro('Visitante');

        expect(estado().firmaRecibe, isNull);
        expect(estado().firmaEntrega, _pngEntrega);
      },
    );
  });

  group('ajustar a lo disponible al confirmar (Escenario 6)', () {
    test('cambia la cantidad y conserva las firmas para reintentar', () async {
      contenedor = ProviderContainer(
        overrides: [
          ventanillaRepositorioProvider.overrideWithValue(_SinExistencia()),
        ],
      );
      addTearDown(contenedor.dispose);
      boletaFirmada();
      await c().confirmar();
      expect(estado().stockInsuficiente?.disponible, 1);

      c().ajustarAStock();

      expect(estado().materiales.single.cantidad, 1);
      expect(estado().stockInsuficiente, isNull);
      expectFirmasConservadas();
      expect(estado().puedeConfirmar, isTrue);
    });
  });

  group('limpiar una firma', () {
    test('"Limpiar firma" borra la firma y sus trazos', () {
      boletaFirmada();

      c().setFirmaRecibe(null);

      expect(estado().firmaRecibe, isNull);
      expect(estado().trazosRecibe, isEmpty);
      expect(estado().firmaEntrega, _pngEntrega);
    });

    test(
      'una firma demasiado grande no reemplaza la anterior ni sus trazos',
      () {
        boletaFirmada();

        c().setFirmaEntrega(Uint8List(tamanoMaxFirma + 1), _trazo(99));

        expect(estado().firmaEntrega, _pngEntrega);
        expect(estado().trazosEntrega.first.offset, const Offset(0, 10));
        expect(estado().error, contains('500 KB'));
      },
    );
  });

  group('lienzo de firma al volver a la confirmación', () {
    Future<void> abrirConfirmacion(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 1920);
      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.reset);
      final conSupervisores = ProviderContainer(
        parent: contenedor,
        overrides: [
          supervisoresProvider.overrideWithValue(const AsyncValue.data([])),
        ],
      );
      addTearDown(conSupervisores.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: conSupervisores,
          child: const MaterialApp(home: Scaffold(body: PasoConfirmacion())),
        ),
      );
      await tester.pump();
    }

    List<SignatureController> lienzos(WidgetTester tester) => tester
        .widgetList<Signature>(find.byType(Signature))
        .map((s) => s.controller)
        .toList();

    testWidgets('las firmas capturadas se vuelven a dibujar', (tester) async {
      boletaFirmada();
      c()
        ..retroceder()
        ..avanzar();

      await abrirConfirmacion(tester);

      final [entrega, recibe] = lienzos(tester);
      expect(entrega.points.map((p) => p.offset), [
        const Offset(0, 10),
        const Offset(20, 30),
      ]);
      expect(recibe.points.map((p) => p.offset), [
        const Offset(50, 10),
        const Offset(70, 30),
      ]);
    });

    testWidgets('si cambió la boleta, los lienzos aparecen vacíos', (
      tester,
    ) async {
      boletaFirmada();
      c()
        ..retroceder()
        ..retroceder()
        ..agregarActivo(_sierra)
        ..avanzar()
        ..marcarTodo(true)
        ..avanzar();

      await abrirConfirmacion(tester);

      final [entrega, recibe] = lienzos(tester);
      expect(entrega.isEmpty, isTrue);
      expect(recibe.isEmpty, isTrue);
    });
  });
}
