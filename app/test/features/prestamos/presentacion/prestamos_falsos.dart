import 'dart:async';
import 'dart:typed_data';

import 'package:almacen_itson/core/archivos/guardador_archivos.dart';
import 'package:almacen_itson/core/errores/error_negocio.dart';
import 'package:almacen_itson/features/prestamos/datos/devolucion.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamo_detalle.dart';
import 'package:almacen_itson/features/prestamos/datos/prestamos_repositorio.dart';
import 'package:almacen_itson/features/prestamos/datos/robo_extravio.dart';
import 'package:dio/dio.dart';

// Préstamos activos, del más reciente (id 20) al más antiguo, como los ordena el
// servidor: 12 vigentes (ids 20 a 9), 2 próximos a vencer (8 y 7) y 6 vencidos (6 a 1).
// Los de id par son de Mario Acosta y los de id impar, de Juan Soto. Los vencidos son
// sierras y los demás, taladros. Préstamo: 17/10/2026 08:57 a.m. (Hermosillo);
// devolución prevista: 20/10/2026 08:57 a.m.
List<PrestamoResumen> prestamosActivos() => [
  for (var id = 20; id >= 1; id--)
    PrestamoResumen(
      id: id,
      folio: 'PRE-2026-${id.toString().padLeft(4, '0')}',
      trabajadorId: id.isEven ? 1 : 2,
      custodio: id.isEven ? 'Mario Acosta' : 'Juan Soto',
      herramienta: id <= 6 ? 'Sierra' : 'Taladro',
      codigo: 'ACT-${id.toString().padLeft(3, '0')}',
      prestadoEn: '2026-10-17T15:57:00Z',
      fechaPrevista: '2026-10-20T15:57:00Z',
      seguimiento: id > 8
          ? SeguimientoPrestamo.vigente
          : id > 6
          ? SeguimientoPrestamo.proximoAVencer
          : SeguimientoPrestamo.vencido,
      diasRestantes: id > 8 ? 3 : (id > 6 ? 0 : null),
      diasRetraso: id <= 6 ? 2 : null,
    ),
];

// Historial: 30 préstamos (id 30 a 1). Los de id múltiplo de 3 ya se devolvieron:
// a tiempo si además es múltiplo de 6 y, si no, con 2 días de retraso. De los que
// siguen sin devolver: id % 5 == 4 lleva 1 día de retraso, id % 5 == 3 se entrega hoy
// y los demás están en plazo con 3 días restantes. En la página 1 (ids 30 a 19):
// a tiempo 30 y 24; tarde 27 y 21; retrasados 29 y 19; se entregan hoy 28 y 23;
// en plazo 26, 25, 22 y 20.
List<PrestamoResumen> prestamosHistorial() => [
  for (var id = 30; id >= 1; id--) _prestamoHistorial(id),
];

PrestamoResumen _prestamoHistorial(int id) {
  final devuelto = id % 3 == 0;
  final seguimiento = devuelto
      ? SeguimientoPrestamo.devuelto
      : id % 5 == 4
      ? SeguimientoPrestamo.vencido
      : id % 5 == 3
      ? SeguimientoPrestamo.proximoAVencer
      : SeguimientoPrestamo.vigente;
  return PrestamoResumen(
    id: id,
    folio: 'PRE-2026-${id.toString().padLeft(4, '0')}',
    custodio: id.isEven ? 'Fernanda Luna' : 'Carlos Lopez',
    herramienta: id <= 5 ? 'Podadora' : 'Destornillador',
    codigo: '${900000 + id}',
    prestadoEn: '2026-10-15T15:40:00Z',
    fechaPrevista: '2026-10-20T15:40:00Z',
    devueltoEn: devuelto ? '2026-10-20T16:50:00Z' : null,
    seguimiento: seguimiento,
    cumplimiento: devuelto
        ? (id % 6 == 0 ? 'A_TIEMPO' : 'CON_RETRASO')
        : seguimiento.api,
    diasRestantes: switch (seguimiento) {
      SeguimientoPrestamo.vigente => 3,
      SeguimientoPrestamo.proximoAVencer => 0,
      _ => null,
    },
    diasRetraso: switch (seguimiento) {
      SeguimientoPrestamo.vencido => 1,
      SeguimientoPrestamo.devuelto => id % 6 == 0 ? 0 : 2,
      _ => null,
    },
  );
}

/// Como el servidor: busca por código, equipo o solicitante, parcial y sin
/// distinguir mayúsculas, solo con 2 caracteres o más.
List<PrestamoResumen> _buscar(List<PrestamoResumen> lista, String consulta) {
  final texto = consulta.trim().toLowerCase();
  if (texto.length < minimoCaracteresBusquedaPrestamos) return lista;
  return lista
      .where(
        (p) =>
            p.codigo.toLowerCase().contains(texto) ||
            p.herramienta.toLowerCase().contains(texto) ||
            p.custodio.toLowerCase().contains(texto),
      )
      .toList();
}

/// Repositorio falso: busca, filtra y pagina como el servidor y guarda lo que se pidió.
class PrestamosRepoFalso extends PrestamosRepositorio {
  PrestamosRepoFalso({
    List<PrestamoResumen>? activos,
    List<PrestamoResumen>? historial,
  }) : activosDatos = activos ?? prestamosActivos(),
       historialDatos = historial ?? prestamosHistorial(),
       super(Dio());

  List<PrestamoResumen> activosDatos;
  List<PrestamoResumen> historialDatos;
  ErrorNegocio? error;

  /// Si no es null, las respuestas esperan a que se complete.
  Completer<void>? pendiente;

  final panelPedidos =
      <
        ({
          int pagina,
          int porPagina,
          String consulta,
          SeguimientoPrestamo? estado,
        })
      >[];
  final historialPedidos = <({int pagina, String consulta})>[];

  /// Búsquedas de GET /prestamos/activos (recepción, HU9).
  final activosPedidos = <({int pagina, String consulta})>[];

  @override
  Future<PaginaPrestamos> activos({
    required int pagina,
    required int porPagina,
    String consulta = '',
  }) async {
    activosPedidos.add((pagina: pagina, consulta: consulta));
    await pendiente?.future;
    if (error != null) throw error!;
    // Todos los activos (vigentes, por vencer y vencidos) que coinciden.
    return _pagina(_buscar(activosDatos, consulta), pagina, porPagina);
  }

  /// Pedidos de la tabla de préstamos activos (estado VIGENTE).
  Iterable<
    ({int pagina, int porPagina, String consulta, SeguimientoPrestamo? estado})
  >
  get pedidosTabla =>
      panelPedidos.where((p) => p.estado == SeguimientoPrestamo.vigente);

  PaginaPrestamos _pagina(
    List<PrestamoResumen> lista,
    int pagina,
    int porPagina,
  ) => PaginaPrestamos(
    items: lista.skip((pagina - 1) * porPagina).take(porPagina).toList(),
    total: lista.length,
    pagina: pagina,
    porPagina: porPagina,
  );

  @override
  Future<PaginaPrestamos> panel({
    required int pagina,
    required int porPagina,
    String consulta = '',
    SeguimientoPrestamo? estado,
    int? trabajadorId,
  }) async {
    panelPedidos.add((
      pagina: pagina,
      porPagina: porPagina,
      consulta: consulta,
      estado: estado,
    ));
    await pendiente?.future;
    if (error != null) throw error!;
    final filtrados = _buscar(
      activosDatos,
      consulta,
    ).where((p) => estado == null || p.seguimiento == estado).toList();
    return _pagina(filtrados, pagina, porPagina);
  }

  @override
  Future<PrestamoDetalle> obtener(int id) async {
    await pendiente?.future;
    if (error != null) throw error!;
    final base = _buscar(activosDatos, '');
    final coincidencias = base.where((p) => p.id == id).toList();
    final p = coincidencias.isNotEmpty
        ? coincidencias.first
        : PrestamoResumen(
            id: id,
            folio: 'PRE-2026-${id.toString().padLeft(4, '0')}',
            custodio: '',
            herramienta: '',
            codigo: '',
            seguimiento: SeguimientoPrestamo.vigente,
          );
    return PrestamoDetalle(
      id: p.id,
      folio: p.folio,
      campusId: 1,
      estado: 'ACTIVO',
      seguimiento: p.seguimiento,
      cumplimiento: p.cumplimiento ?? p.seguimiento.api,
      diasRestantes: p.diasRestantes,
      diasRetraso: p.diasRetraso,
      activo: PrestamoDetalleActivo(
        id: p.id,
        codigo: p.codigo,
        nombre: p.herramienta,
        modelo: p.modelo ?? '',
        numeroSerie: p.numeroSerie ?? '',
      ),
      solicitante: PrestamoSolicitante(
        trabajadorId: p.trabajadorId,
        nombre: p.custodio,
      ),
      prestadoEn: p.prestadoEn ?? '',
      fechaPrevista: p.fechaPrevista ?? '',
      devueltoEn: p.devueltoEn,
      diasPrestamo: 3,
    );
  }

  /// Devoluciones recibidas (HU9), con el id del préstamo.
  final devoluciones = <({int prestamoId, SolicitudDevolucion solicitud})>[];

  /// Respuesta de la próxima devolución.
  ResultadoDevolucion resultadoDevolucion = const ResultadoDevolucion(
    devolucionId: 12,
    folio: 'DEV-2026-0012',
    diasRetraso: 0,
    estadoActivo: EstadoActivoDevuelto.disponible,
    devueltoEn: '2026-10-19T15:00:00.000Z',
  );

  /// Si no es null, la devolución falla con este error.
  ErrorNegocio? errorDevolucion;

  /// Si no es null, la devolución espera a que se complete.
  Completer<void>? devolucionPendiente;

  /// Reportes de robo/extravío recibidos (HU9 E4), con el cuerpo que se mandaría.
  final reportesRobo = <({int prestamoId, Map<String, dynamic> cuerpo})>[];

  /// Folio que responde el próximo reporte de robo/extravío.
  String folioRobo = 'ROB-2026-0001';

  /// Si no es null, el reporte de robo/extravío falla con este error.
  ErrorNegocio? errorRobo;

  /// Si no es null, el reporte de robo/extravío espera a que se complete.
  Completer<void>? roboPendiente;

  @override
  Future<String> reportarRoboExtravio(
    int prestamoId,
    DeclaracionRoboExtravio declaracion,
  ) async {
    reportesRobo.add((prestamoId: prestamoId, cuerpo: declaracion.toJson()));
    await roboPendiente?.future;
    if (errorRobo != null) throw errorRobo!;
    return folioRobo;
  }

  @override
  Future<ResultadoDevolucion> registrarDevolucion(
    int prestamoId,
    SolicitudDevolucion solicitud,
  ) async {
    devoluciones.add((prestamoId: prestamoId, solicitud: solicitud));
    await devolucionPendiente?.future;
    if (errorDevolucion != null) throw errorDevolucion!;
    return resultadoDevolucion;
  }

  @override
  Future<PaginaPrestamos> historial({
    required int pagina,
    required int porPagina,
    String consulta = '',
  }) async {
    historialPedidos.add((pagina: pagina, consulta: consulta));
    await pendiente?.future;
    if (error != null) throw error!;
    return _pagina(_buscar(historialDatos, consulta), pagina, porPagina);
  }

  /// Exportaciones pedidas (AI-118): pantalla y búsqueda.
  final exportaciones =
      <({VistaExportacionPrestamos vista, String consulta})>[];

  /// Total que responde la exportación (X-Total-Resultados).
  int totalExportado = 3;

  /// Si no es null, la exportación falla con este error.
  ErrorNegocio? errorExportar;

  /// Si no es null, la exportación espera a que se complete.
  Completer<void>? exportarPendiente;

  @override
  Future<ArchivoPrestamos> exportar({
    required VistaExportacionPrestamos vista,
    String consulta = '',
    SeguimientoPrestamo? estado,
    int? trabajadorId,
  }) async {
    exportaciones.add((vista: vista, consulta: consulta));
    await exportarPendiente?.future;
    if (errorExportar != null) throw errorExportar!;
    return ArchivoPrestamos(
      nombre: 'prestamos-2026-12-06.xlsx',
      bytes: Uint8List.fromList([0x50, 0x4B, 0x03, 0x04]),
      total: totalExportado,
    );
  }
}

/// Guardador falso: anota los archivos en lugar de escribir en Descargas.
class GuardadorFalso implements GuardadorArchivos {
  final nombres = <String>[];
  ErrorNegocio? error;

  @override
  Future<String> guardarEnDescargas({
    required String nombre,
    required Uint8List bytes,
  }) async {
    if (error != null) throw error!;
    nombres.add(nombre);
    return 'Descargas';
  }
}
