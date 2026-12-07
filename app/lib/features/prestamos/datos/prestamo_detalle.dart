import 'prestamo.dart';
import 'robo_extravio.dart';

/// Condición física registrada al cerrar un préstamo devuelto (HU9).
/// En base datos: `devoluciones.condicion in ('BUEN_ESTADO','DANADO')`.
enum CondicionDevolucion {
  buenEstado('BUEN_ESTADO', 'Buen estado'),
  danado('DANADO', 'Dañado'),
  desconocido('', '—');

  const CondicionDevolucion(this.api, this.etiqueta);

  /// Valor que manda el API (`devolucion.condicion`).
  final String api;

  /// Texto en español para mostrar.
  final String etiqueta;

  static CondicionDevolucion desdeApi(String? valor) => values.firstWhere(
    (c) => c.api == valor && c != desconocido,
    orElse: () => desconocido,
  );
}

/// Condición de la devolución de un préstamo cerrado (GET /prestamos/:id → `devolucion`).
class DevolucionDetalle {
  const DevolucionDetalle({
    required this.folio,
    required this.devueltoEn,
    required this.condicion,
    this.descripcionDano,
    this.observaciones,
    required this.diasRetraso,
  });

  /// Folio `DEV-AAAA-NNNN`.
  final String folio;
  final String devueltoEn;

  /// `BUEN_ESTADO` o `DANADO` tal como lo manda el servidor.
  final String condicion;
  CondicionDevolucion get condicionTipo =>
      CondicionDevolucion.desdeApi(condicion);

  /// Obligatoria si `condicion == 'DANADO'`.
  final String? descripcionDano;
  final String? observaciones;

  /// Días de retraso calculados y guardados por el servidor (no cambian).
  final int diasRetraso;

  factory DevolucionDetalle.fromJson(Map<String, dynamic> json) =>
      DevolucionDetalle(
        folio: json['folio'] as String? ?? '',
        devueltoEn: json['devueltoEn'] as String? ?? '',
        condicion: json['condicion'] as String? ?? '',
        descripcionDano: json['descripcionDano'] as String?,
        observaciones: json['observaciones'] as String?,
        diasRetraso: (json['diasRetraso'] as num?)?.toInt() ?? 0,
      );
}

/// Declaración de robo o extravío de un préstamo cerrado (`reporteRobo`).
class ReporteRobo {
  const ReporteRobo({
    required this.folio,
    required this.declaracion,
    required this.reportadoEn,
    this.tipo,
    this.fechaIncidente,
    this.horaIncidente,
    this.lugar,
  });

  /// Folio del reporte.
  final String folio;

  /// Declaración obligatoria, no vacía, tal como la registró el almacenista.
  final String declaracion;
  final String reportadoEn;

  /// AI-103: datos del incidente. null en reportes anteriores.
  final TipoIncidente? tipo;

  /// AAAA-MM-DD.
  final String? fechaIncidente;

  /// HH:MM (24 h).
  final String? horaIncidente;
  final String? lugar;

  /// "18/10/2026 a las 02:30 p.m.", "18/10/2026" o null si no hay fecha.
  String? get cuandoOcurrio {
    final partes = fechaIncidente?.split('-');
    if (partes == null || partes.length != 3) return null;
    final dia = '${partes[2]}/${partes[1]}/${partes[0]}';
    final hm = horaIncidente?.split(':');
    if (hm == null || hm.length < 2) return dia;
    final hora = int.tryParse(hm[0]);
    final minuto = int.tryParse(hm[1]);
    if (hora == null || minuto == null) return dia;
    return '$dia a las ${horaLegible(hora, minuto)}';
  }

  factory ReporteRobo.fromJson(Map<String, dynamic> json) => ReporteRobo(
    folio: json['folio'] as String? ?? '',
    declaracion: json['declaracion'] as String? ?? '',
    reportadoEn: json['reportadoEn'] as String? ?? '',
    tipo: TipoIncidente.desdeApi(json['tipo'] as String?),
    fechaIncidente: json['fechaIncidente'] as String?,
    horaIncidente: json['horaIncidente'] as String?,
    lugar: json['lugar'] as String?,
  );
}

/// Activo/ herramienta del préstamo (`activo` en GET /prestamos/:id).
class PrestamoDetalleActivo {
  const PrestamoDetalleActivo({
    required this.id,
    required this.codigo,
    required this.nombre,
    required this.modelo,
    required this.numeroSerie,
  });

  final int id;

  /// Código de activo (`codigo`), ej. `912391` o `TAL-001`.
  final String codigo;

  /// Herramienta / equipo (`nombre`, en listas se llama `herramienta`).
  final String nombre;
  final String modelo;
  final String numeroSerie;

  factory PrestamoDetalleActivo.fromJson(Map<String, dynamic> json) =>
      PrestamoDetalleActivo(
        id: (json['id'] as num?)?.toInt() ?? 0,
        codigo: json['codigo'] as String? ?? '',
        nombre:
            json['nombre'] as String? ?? json['herramienta'] as String? ?? '',
        modelo: json['modelo'] as String? ?? '',
        numeroSerie: json['numeroSerie'] as String? ?? '',
      );
}

/// Solicitante del préstamo (`solicitante`; en listas se llama `custodio`).
class PrestamoSolicitante {
  const PrestamoSolicitante({required this.trabajadorId, required this.nombre});

  final int? trabajadorId;
  final String nombre;

  factory PrestamoSolicitante.fromJson(Map<String, dynamic> json) =>
      PrestamoSolicitante(
        trabajadorId: (json['trabajadorId'] as num?)?.toInt(),
        nombre: json['nombre'] as String? ?? json['custodio'] as String? ?? '',
      );
}

/// Los 4 estados del modal de detalle (HU10). Reutiliza [SeguimientoPrestamo] internamente.
enum PrestamoDetalleEstado { vencido, enPrestamo, aTiempo, roboExtravio }

/// Detalle completo de un préstamo (GET /prestamos/:id). Fechas ISO 8601; se muestran
/// en Hermosillo. `devolucion` si `estado=='DEVUELTO'`; `reporteRobo` si `ROBO_EXTRAVIO`.
class PrestamoDetalle {
  const PrestamoDetalle({
    required this.id,
    required this.folio,
    this.boletaFolio,
    this.numeroSolicitud,
    required this.campusId,
    required this.estado,
    required this.seguimiento,
    required this.cumplimiento,
    this.diasRestantes,
    this.diasRetraso,
    required this.activo,
    required this.solicitante,
    required this.prestadoEn,
    required this.fechaPrevista,
    this.devueltoEn,
    required this.diasPrestamo,
    this.devolucion,
    this.reporteRobo,
  });

  final int id;
  final String folio;
  final String? boletaFolio;
  final String? numeroSolicitud;
  final int campusId;

  /// `ACTIVO`, `DEVUELTO`, `ROBO_EXTRAVIO`.
  final String estado;

  /// `VIGENTE`, `PROXIMO_A_VENCER`, `VENCIDO`, `DEVUELTO`, `ROBO_EXTRAVIO`.
  final SeguimientoPrestamo seguimiento;

  /// `VIGENTE`/`PROXIMO_A_VENCER`/`VENCIDO` (abiertos), `A_TIEMPO`/`CON_RETRASO` (devuelto),
  /// `ROBO_EXTRAVIO`.
  final String cumplimiento;
  final int? diasRestantes;
  final int? diasRetraso;
  final PrestamoDetalleActivo activo;
  final PrestamoSolicitante solicitante;
  final String prestadoEn;
  final String fechaPrevista;
  final String? devueltoEn;
  final int diasPrestamo;
  final DevolucionDetalle? devolucion;
  final ReporteRobo? reporteRobo;

  bool get cerrado =>
      estado != 'ACTIVO' ||
      seguimiento == SeguimientoPrestamo.devuelto ||
      seguimiento == SeguimientoPrestamo.roboExtravio;
  bool get devuelto =>
      estado == 'DEVUELTO' || seguimiento == SeguimientoPrestamo.devuelto;
  bool get roboExtravio =>
      estado == 'ROBO_EXTRAVIO' ||
      seguimiento == SeguimientoPrestamo.roboExtravio;

  /// Estado del modal (4 valores). `CON_RETRASO` sigue siendo [PrestamoDetalleEstado.aTiempo]
  /// como préstamo cerrado, pero la etiqueta de cumplimiento dice `Retraso de X días`.
  PrestamoDetalleEstado get estadoModal {
    if (roboExtravio) return PrestamoDetalleEstado.roboExtravio;
    if (devuelto) return PrestamoDetalleEstado.aTiempo;
    if (seguimiento == SeguimientoPrestamo.vencido) {
      return PrestamoDetalleEstado.vencido;
    }
    return PrestamoDetalleEstado.enPrestamo;
  }

  factory PrestamoDetalle.fromJson(Map<String, dynamic> json) =>
      PrestamoDetalle(
        id: (json['id'] as num?)?.toInt() ?? 0,
        folio: json['folio'] as String? ?? '',
        boletaFolio: json['boletaFolio'] as String?,
        numeroSolicitud: json['numeroSolicitud'] as String?,
        campusId: (json['campusId'] as num?)?.toInt() ?? 0,
        estado: json['estado'] as String? ?? '',
        seguimiento: SeguimientoPrestamo.desdeApi(
          json['seguimiento'] as String?,
        ),
        cumplimiento: json['cumplimiento'] as String? ?? '',
        diasRestantes: (json['diasRestantes'] as num?)?.toInt(),
        diasRetraso: (json['diasRetraso'] as num?)?.toInt(),
        activo: PrestamoDetalleActivo.fromJson(
          (json['activo'] as Map<String, dynamic>?) ?? const {},
        ),
        solicitante: PrestamoSolicitante.fromJson(
          (json['solicitante'] as Map<String, dynamic>?) ?? const {},
        ),
        prestadoEn: json['prestadoEn'] as String? ?? '',
        fechaPrevista: json['fechaPrevista'] as String? ?? '',
        devueltoEn: json['devueltoEn'] as String?,
        diasPrestamo: (json['diasPrestamo'] as num?)?.toInt() ?? 0,
        devolucion: json['devolucion'] == null
            ? null
            : DevolucionDetalle.fromJson(
                json['devolucion'] as Map<String, dynamic>,
              ),
        reporteRobo: json['reporteRobo'] == null
            ? null
            : ReporteRobo.fromJson(json['reporteRobo'] as Map<String, dynamic>),
      );
}

// HU10 `X días`, con singular `1 día` (`Quedan 1 día`, `Retraso de 1 día`).
String _dias(int n) => n == 1 ? '1 día' : '$n días';

/// Días de retraso de un préstamo ya devuelto (calendario Hermosillo, lo calcula el
/// servidor): `devolucion.diasRetraso` manda; si no hay devolución, `diasRetraso`.
int diasRetrasoDetalle(PrestamoDetalle p) =>
    p.devolucion?.diasRetraso ?? p.diasRetraso ?? 0;

/// Devuelto con retraso: el servidor lo marca `CON_RETRASO`, o hay días de retraso > 0.
/// `CON_RETRASO` con 0 días (mismo día, después de la hora) también es retraso.
bool conRetrasoDetalle(PrestamoDetalle p) =>
    p.cumplimiento == 'CON_RETRASO' || diasRetrasoDetalle(p) > 0;

/// Cuánto duró (o lleva) el retraso. Si pasó al menos un día calendario usa los días
/// del servidor ("2 días"). Si fue el mismo día, después de la hora prevista, el
/// servidor manda 0 días, así que se calculan las horas: "3 horas", "1 hora" o
/// "menos de 1 hora". Devuelto: hasta la devolución; sin devolver: hasta [ahora].
/// null si faltan las fechas para calcularlo.
String? duracionRetrasoDetalle(PrestamoDetalle p, {DateTime? ahora}) {
  final dias = diasRetrasoDetalle(p);
  if (dias > 0) return _dias(dias);
  final previsto = DateTime.tryParse(p.fechaPrevista);
  final fin = p.devuelto
      ? DateTime.tryParse(p.devolucion?.devueltoEn ?? p.devueltoEn ?? '')
      : (ahora ?? DateTime.now());
  if (previsto == null || fin == null) return null;
  return textoHoras(fin.difference(previsto));
}

String _textoRetraso(PrestamoDetalle p, DateTime? ahora) {
  final duracion = duracionRetrasoDetalle(p, ahora: ahora);
  return duracion == null ? 'Con retraso' : 'Retraso de $duracion';
}

/// Categoría de cumplimiento del préstamo; define el color de sus píldoras, el mismo
/// que en el historial (ver `EtiquetaCumplimiento.colores`).
Cumplimiento cumplimientoDetalle(PrestamoDetalle p) {
  if (p.roboExtravio) return Cumplimiento.roboExtravio;
  if (p.devuelto) {
    return conRetrasoDetalle(p) ? Cumplimiento.tarde : Cumplimiento.aTiempo;
  }
  return switch (p.seguimiento) {
    SeguimientoPrestamo.vencido => Cumplimiento.retrasado,
    SeguimientoPrestamo.proximoAVencer => Cumplimiento.porVencer,
    SeguimientoPrestamo.vigente => Cumplimiento.enPlazo,
    _ => Cumplimiento.desconocido,
  };
}

/// Texto de cumplimiento HU10 para el modal de detalle: `A tiempo`,
/// `Retraso de X días` / `Retraso de X horas`, `Quedan X días`, `Vence hoy`,
/// `Vence mañana` o `Robo o extravío`. [ahora] solo se usa en pruebas.
String textoCumplimientoDetalle(PrestamoDetalle p, {DateTime? ahora}) {
  switch (cumplimientoDetalle(p)) {
    case Cumplimiento.roboExtravio:
      return 'Robo o extravío';
    case Cumplimiento.aTiempo:
      return 'A tiempo';
    case Cumplimiento.tarde:
    case Cumplimiento.retrasado:
      return _textoRetraso(p, ahora);
    case Cumplimiento.porVencer:
      return (p.diasRestantes ?? 0) <= 0 ? 'Vence hoy' : 'Vence mañana';
    case Cumplimiento.enPlazo:
      final dias = p.diasRestantes;
      if (dias == null) return 'En plazo';
      return dias == 1 ? 'Queda 1 día' : 'Quedan ${_dias(dias)}';
    case Cumplimiento.desconocido:
      return '—';
  }
}
