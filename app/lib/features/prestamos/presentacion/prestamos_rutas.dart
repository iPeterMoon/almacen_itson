import 'package:go_router/go_router.dart';

import 'prestamos_page.dart';

/// Pantalla principal de Préstamos: panel de activos e historial (HU10).
/// Debe coincidir con SeccionApp.prestamos.ruta (barra de navegación inferior).
const rutaPrestamos = '/prestamos';

/// Rutas del feature. Se agregan al GoRouter principal (app.dart).
final rutasPrestamos = <GoRoute>[
  GoRoute(
    path: rutaPrestamos,
    builder: (context, state) => const PrestamosPage(),
  ),
];
