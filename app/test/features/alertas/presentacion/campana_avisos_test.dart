import 'dart:async';

import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/features/alertas/datos/notificacion.dart';
import 'package:almacen_itson/features/alertas/datos/notificaciones_repositorio.dart';
import 'package:almacen_itson/features/alertas/presentacion/campana_avisos.dart';
import 'package:almacen_itson/features/alertas/presentacion/notificaciones_controlador.dart';
import 'package:almacen_itson/features/autenticacion/datos/almacen_sesion.dart';
import 'package:almacen_itson/features/autenticacion/datos/sesion.dart';
import 'package:almacen_itson/features/autenticacion/presentacion/sesion_controlador.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Simula el servidor de avisos: guarda los no leídos y cuenta las llamadas.
class RepositorioAvisosFalso implements NotificacionesRepositorio {
  RepositorioAvisosFalso(this.avisos);

  List<Notificacion> avisos;
  ErrorNegocio? errorAlMarcar;
  int consultas = 0;
  final marcados = <int?>[];
  // Si no es null, listar() responde con lo que había al pedirlo, pero hasta
  // que la prueba completa este Completer (simula una red lenta).
  Completer<void>? pausaListar;

  @override
  Future<NotificacionesDelUsuario> listar() async {
    consultas++;
    final respuesta =
        NotificacionesDelUsuario(notificaciones: List.of(avisos), noLeidas: avisos.length);
    if (pausaListar != null) await pausaListar!.future;
    return respuesta;
  }

  @override
  Future<int> marcarLeidas({int? id}) async {
    if (errorAlMarcar != null) throw errorAlMarcar!;
    marcados.add(id);
    avisos = id == null ? [] : avisos.where((a) => a.id != id).toList();
    return avisos.length;
  }
}

Notificacion aviso(int id, {int prestamo = 40}) => Notificacion(
      id: id,
      tipo: Notificacion.tipoPrestamoVencido,
      titulo: 'Préstamo vencido',
      mensaje: 'Taladro TAL-00$id con Juan Pérez Soto · 2 día(s) de retraso',
      referenciaTipo: 'prestamos',
      referenciaId: prestamo,
      fechaAviso: '2026-12-02',
      creadoEn: '2026-12-02T15:30:00.000Z',
    );

Sesion sesion() => Sesion(
      accessToken: 'a',
      refreshToken: 'r',
      expiraEn: DateTime.now().add(const Duration(hours: 1)),
      usuario: const UsuarioSesion(
        id: 'u1',
        nombre: 'Almacenista',
        email: 'a@itson.mx',
        rol: 'ALMACENISTA',
        campusId: 1,
        campus: 'Náinari',
      ),
    );

// Igual que la campana en pantalla: alguien escucha los avisos (en Riverpod 3 un
// proveedor sin oyentes queda en pausa) y la sesión guardada ya se leyó.
Future<ProviderContainer> contenedor(RepositorioAvisosFalso repo, {Sesion? conSesion}) async {
  final c = ProviderContainer(overrides: [
    proveedorAlmacenSesion.overrideWithValue(AlmacenSesionMemoria(conSesion)),
    proveedorNotificacionesRepositorio.overrideWithValue(repo),
  ]);
  addTearDown(c.dispose);
  c.listen(notificacionesProvider, (_, _) {});
  await c.read(controladorSesionProvider.future);
  return c;
}

Future<void> montar(WidgetTester tester, RepositorioAvisosFalso repo,
    {AbrirDetallePrestamo? abrir}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      proveedorAlmacenSesion.overrideWithValue(AlmacenSesionMemoria(sesion())),
      proveedorNotificacionesRepositorio.overrideWithValue(repo),
      proveedorAbrirDetallePrestamo.overrideWithValue(abrir),
    ],
    child: MaterialApp(
      home: Scaffold(appBar: AppBar(actions: const [CampanaAvisos()])),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('NotificacionesControlador', () {
    test('sin sesión no consulta al servidor', () async {
      final repo = RepositorioAvisosFalso([aviso(1)]);
      final c = await contenedor(repo);

      final r = await c.read(notificacionesProvider.future);

      expect(r.noLeidas, 0);
      expect(repo.consultas, 0);
    });

    test('con sesión consulta los avisos al iniciar', () async {
      final repo = RepositorioAvisosFalso([aviso(1), aviso(2)]);
      final c = await contenedor(repo, conSesion: sesion());

      final r = await c.read(notificacionesProvider.future);

      expect(r.noLeidas, 2);
      expect(repo.consultas, 1);
    });

    test('marcar uno lo quita de la lista y actualiza el conteo', () async {
      final repo = RepositorioAvisosFalso([aviso(1), aviso(2)]);
      final c = await contenedor(repo, conSesion: sesion());
      await c.read(notificacionesProvider.future);

      await c.read(notificacionesProvider.notifier).marcarLeida(aviso(1));

      final r = c.read(notificacionesProvider).value!;
      expect(r.notificaciones.map((n) => n.id), [2]);
      expect(r.noLeidas, 1);
      expect(repo.marcados, [1]);
    });

    test('marcar todos deja la lista vacía', () async {
      final repo = RepositorioAvisosFalso([aviso(1), aviso(2)]);
      final c = await contenedor(repo, conSesion: sesion());
      await c.read(notificacionesProvider.future);

      await c.read(notificacionesProvider.notifier).marcarTodas();

      expect(c.read(notificacionesProvider).value!.noLeidas, 0);
      expect(repo.marcados, [null]);
    });

    test('si falla al marcar, la lista no cambia y el error se propaga', () async {
      final repo = RepositorioAvisosFalso([aviso(1)])
        ..errorAlMarcar = const ErrorNegocio('X', 'No se pudo marcar.');
      final c = await contenedor(repo, conSesion: sesion());
      await c.read(notificacionesProvider.future);

      await expectLater(
        c.read(notificacionesProvider.notifier).marcarLeida(aviso(1)),
        throwsA(isA<ErrorNegocio>()),
      );
      expect(c.read(notificacionesProvider).value!.noLeidas, 1);
    });

    test('una recarga lenta no devuelve un aviso que ya se marcó', () async {
      final repo = RepositorioAvisosFalso([aviso(1), aviso(2)]);
      final c = await contenedor(repo, conSesion: sesion());
      await c.read(notificacionesProvider.future);

      repo.pausaListar = Completer<void>();
      final recarga = c.read(notificacionesProvider.notifier).recargar();
      await c.read(notificacionesProvider.notifier).marcarLeida(aviso(1));
      repo.pausaListar!.complete();
      await recarga;

      final r = c.read(notificacionesProvider).value!;
      expect(r.notificaciones.map((n) => n.id), [2]);
      expect(r.noLeidas, 1);
    });

    test('una recarga que termina después de cerrar sesión no falla ni deja avisos', () async {
      final repo = RepositorioAvisosFalso([aviso(1)]);
      final c = await contenedor(repo, conSesion: sesion());
      await c.read(notificacionesProvider.future);

      repo.pausaListar = Completer<void>();
      final recarga = c.read(notificacionesProvider.notifier).recargar();
      await c.read(controladorSesionProvider.notifier).cerrarSesion();
      // Fuerza la reconstrucción sin sesión antes de que llegue la respuesta.
      expect((await c.read(notificacionesProvider.future)).noLeidas, 0);
      repo.pausaListar!.complete();
      await recarga;

      expect(c.read(notificacionesProvider).value!.noLeidas, 0);
    });
  });

  group('CampanaAvisos', () {
    testWidgets('muestra el contador de avisos sin leer', (tester) async {
      await montar(tester, RepositorioAvisosFalso([aviso(1), aviso(2), aviso(3)]));

      expect(find.text('3'), findsOneWidget);
      expect(find.byTooltip('Notificaciones: 3 sin leer'), findsOneWidget);
    });

    testWidgets('sin avisos no muestra contador y la lista lo dice', (tester) async {
      await montar(tester, RepositorioAvisosFalso([]));

      expect(find.byType(Badge), findsOneWidget);
      expect(find.text('0'), findsNothing);

      await tester.tap(find.byTooltip('Notificaciones'));
      await tester.pumpAndSettle();
      expect(find.text('No tienes avisos pendientes'), findsOneWidget);
    });

    testWidgets('abre la lista y marca todas como leídas', (tester) async {
      final repo = RepositorioAvisosFalso([aviso(1), aviso(2)]);
      await montar(tester, repo);

      await tester.tap(find.byType(CampanaAvisos));
      await tester.pumpAndSettle();
      expect(find.text('Préstamo vencido'), findsNWidgets(2));
      expect(find.textContaining('TAL-001'), findsOneWidget);
      expect(find.text('02/12/2026'), findsNWidgets(2));

      await tester.tap(find.text('Marcar todas como leídas'));
      await tester.pumpAndSettle();

      expect(repo.marcados, [null]);
      expect(find.text('No tienes avisos pendientes'), findsOneWidget);
      expect(find.text('2'), findsNothing);
    });

    testWidgets('tocar un aviso lo marca como leído y abre el préstamo', (tester) async {
      final repo = RepositorioAvisosFalso([aviso(1, prestamo: 40), aviso(2, prestamo: 41)]);
      int? abierto;
      await montar(tester, repo, abrir: (_, id) => abierto = id);

      await tester.tap(find.byType(CampanaAvisos));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('TAL-002'));
      await tester.pumpAndSettle();

      expect(repo.marcados, [2]);
      expect(abierto, 41);
      expect(find.byType(PanelAvisos), findsNothing);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('si falla al marcar muestra el mensaje del servidor', (tester) async {
      final repo = RepositorioAvisosFalso([aviso(1)])
        ..errorAlMarcar = const ErrorNegocio('X', 'No se pudo marcar el aviso.');
      await montar(tester, repo);

      await tester.tap(find.byType(CampanaAvisos));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Marcar como leído'));
      await tester.pumpAndSettle();

      expect(find.text('No se pudo marcar el aviso.'), findsOneWidget);
      expect(find.textContaining('TAL-001'), findsOneWidget);
    });
  });
}
