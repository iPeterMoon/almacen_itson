/// Seguimiento de un préstamo tal como lo calcula el servidor (vista_seguimiento_prestamos).
/// El panel solo trae los tres primeros; el historial trae también los cerrados.
enum SeguimientoPrestamo {
  vigente('VIGENTE'),
  proximoAVencer('PROXIMO_A_VENCER'),
  vencido('VENCIDO'),
  devuelto('DEVUELTO'),
  roboExtravio('ROBO_EXTRAVIO'),

  /// Un valor que esta versión de la app no conoce: se muestra sin indicador.
  desconocido('');

  const SeguimientoPrestamo(this.api);

  /// Valor que usa el API (parámetro `estado` y campo `seguimiento`).
  final String api;

  /// Los que se pueden filtrar en el panel de préstamos activos.
  static const delPanel = [vigente, proximoAVencer, vencido];

  static SeguimientoPrestamo desdeApi(String? valor) => values.firstWhere(
    (s) => s.api == valor && s != desconocido,
    orElse: () => desconocido,
  );
}

/// Un préstamo del panel (GET /prestamos) o del historial (GET /prestamos/historial).
/// Las fechas vienen en ISO 8601; la pantalla las convierte a Hermosillo al mostrarlas.
class PrestamoResumen {
  const PrestamoResumen({
    required this.id,
    required this.folio,
    required this.custodio,
    required this.herramienta,
    required this.codigo,
    required this.seguimiento,
    this.trabajadorId,
    this.modelo,
    this.numeroSerie,
    this.prestadoEn,
    this.fechaPrevista,
    this.devueltoEn,
    this.cumplimiento,
    this.diasRestantes,
    this.diasRetraso,
  });

  final int id;
  final String folio;
  final int? trabajadorId;

  /// Trabajador que tiene el activo (el "solicitante" del préstamo).
  final String custodio;
  final String herramienta;
  final String codigo;
  final String? modelo;
  final String? numeroSerie;
  final String? prestadoEn;
  final String? fechaPrevista;

  /// Solo en el historial; null mientras no se devuelva.
  final String? devueltoEn;
  final SeguimientoPrestamo seguimiento;

  /// Solo en el historial: 'A_TIEMPO' o 'CON_RETRASO' en los devueltos; en los
  /// demás repite el seguimiento.
  final String? cumplimiento;

  /// Viene en VIGENTE y PROXIMO_A_VENCER.
  final int? diasRestantes;

  /// Viene en VENCIDO.
  final int? diasRetraso;

  factory PrestamoResumen.fromJson(Map<String, dynamic> json) =>
      PrestamoResumen(
        id: (json['id'] as num).toInt(),
        folio: json['folio'] as String? ?? '',
        trabajadorId: (json['trabajadorId'] as num?)?.toInt(),
        custodio: json['custodio'] as String? ?? '',
        herramienta: json['herramienta'] as String? ?? '',
        codigo: json['codigo'] as String? ?? '',
        modelo: json['modelo'] as String?,
        numeroSerie: json['numeroSerie'] as String?,
        prestadoEn: json['prestadoEn'] as String?,
        fechaPrevista: json['fechaPrevista'] as String?,
        devueltoEn: json['devueltoEn'] as String?,
        seguimiento: SeguimientoPrestamo.desdeApi(
          json['seguimiento'] as String?,
        ),
        cumplimiento: json['cumplimiento'] as String?,
        diasRestantes: (json['diasRestantes'] as num?)?.toInt(),
        diasRetraso: (json['diasRetraso'] as num?)?.toInt(),
      );
}

/// Cuántos préstamos activos hay de cada estado (`conteos` del panel). Respetan el
/// filtro de custodio pero no el de estado: así los indicadores no cambian al elegir uno.
class ConteosSeguimiento {
  const ConteosSeguimiento({
    this.vigentes = 0,
    this.proximosAVencer = 0,
    this.vencidos = 0,
  });

  final int vigentes;
  final int proximosAVencer;
  final int vencidos;

  int get total => vigentes + proximosAVencer + vencidos;

  /// Conteo del estado indicado; null = todos los activos.
  int de(SeguimientoPrestamo? estado) => switch (estado) {
    null => total,
    SeguimientoPrestamo.vigente => vigentes,
    SeguimientoPrestamo.proximoAVencer => proximosAVencer,
    SeguimientoPrestamo.vencido => vencidos,
    _ => 0,
  };

  factory ConteosSeguimiento.fromJson(Map<String, dynamic>? json) {
    int leer(String clave) => (json?[clave] as num?)?.toInt() ?? 0;
    return ConteosSeguimiento(
      vigentes: leer('VIGENTE'),
      proximosAVencer: leer('PROXIMO_A_VENCER'),
      vencidos: leer('VENCIDO'),
    );
  }
}

/// Una página del panel o del historial: { datos, total, pagina, porPagina, conteos? }.
class PaginaPrestamos {
  const PaginaPrestamos({
    required this.items,
    required this.total,
    required this.pagina,
    required this.porPagina,
    this.conteos = const ConteosSeguimiento(),
  });

  final List<PrestamoResumen> items;

  /// Préstamos que cumplen los filtros, en todas las páginas.
  final int total;
  final int pagina; // empieza en 1
  final int porPagina;

  /// Solo los manda el panel; en el historial quedan en cero.
  final ConteosSeguimiento conteos;

  int get totalPaginas => total == 0 ? 1 : (total + porPagina - 1) ~/ porPagina;

  /// [pagina] y [porPagina] son los que se pidieron, por si la respuesta no los trae.
  factory PaginaPrestamos.fromJson(
    Map<String, dynamic> json, {
    required int pagina,
    required int porPagina,
  }) {
    final items = [
      for (final f in json['datos'] as List<dynamic>)
        PrestamoResumen.fromJson(f as Map<String, dynamic>),
    ];
    return PaginaPrestamos(
      items: items,
      total: (json['total'] as num?)?.toInt() ?? items.length,
      pagina: (json['pagina'] as num?)?.toInt() ?? pagina,
      porPagina: (json['porPagina'] as num?)?.toInt() ?? porPagina,
      conteos: ConteosSeguimiento.fromJson(
        json['conteos'] as Map<String, dynamic>?,
      ),
    );
  }
}

String _dias(int n) => n == 1 ? '1 día' : '$n días';

/// Texto del indicador de estado de un préstamo activo (HU10 E1-E3):
/// "Activo · Quedan X días", "Próximo a vencer · Se entrega hoy" o
/// "Vencido · Retraso de X días".
String textoSeguimiento(PrestamoResumen p) {
  switch (p.seguimiento) {
    case SeguimientoPrestamo.vigente:
      // Solo los días que le quedan (píldora azul de la tabla de préstamos activos).
      final dias = p.diasRestantes;
      if (dias == null) return 'En plazo';
      return dias == 1 ? 'Queda 1 día' : 'Quedan ${_dias(dias)}';
    case SeguimientoPrestamo.proximoAVencer:
      final dias = p.diasRestantes;
      if (dias == null) return 'Próximo a vencer';
      return dias <= 0
          ? 'Próximo a vencer · Se entrega hoy'
          : 'Próximo a vencer · Queda ${_dias(dias)}';
    case SeguimientoPrestamo.vencido:
      final dias = p.diasRetraso;
      return dias == null || dias <= 0
          ? 'Vencido'
          : 'Vencido · Retraso de ${_dias(dias)}';
    case SeguimientoPrestamo.devuelto:
      return p.cumplimiento == 'CON_RETRASO'
          ? 'Devuelto con retraso'
          : 'Devuelto a tiempo';
    case SeguimientoPrestamo.roboExtravio:
      return 'Robo o extravío';
    case SeguimientoPrestamo.desconocido:
      return '—';
  }
}

/// Cómo va un préstamo respecto a su fecha prevista, para la píldora "Estado" del
/// historial: devuelto a tiempo, devuelto tarde, sin devolver (en plazo o con
/// retraso) o reportado por robo/extravío.
enum Cumplimiento {
  aTiempo,
  tarde,
  enPlazo,
  porVencer,
  retrasado,
  roboExtravio,
  desconocido,
}

Cumplimiento cumplimientoDe(PrestamoResumen p) => switch (p.seguimiento) {
  SeguimientoPrestamo.devuelto =>
    p.cumplimiento == 'CON_RETRASO' ? Cumplimiento.tarde : Cumplimiento.aTiempo,
  SeguimientoPrestamo.vigente => Cumplimiento.enPlazo,
  SeguimientoPrestamo.proximoAVencer => Cumplimiento.porVencer,
  SeguimientoPrestamo.vencido => Cumplimiento.retrasado,
  SeguimientoPrestamo.roboExtravio => Cumplimiento.roboExtravio,
  SeguimientoPrestamo.desconocido => Cumplimiento.desconocido,
};

/// Texto corto de la píldora "Estado" del historial. Si ya se devolvió lo dice la
/// columna de devolución, así que la píldora solo da el resultado:
/// "A tiempo", "Tardío", "Quedan 3 días", "Vence hoy" o "Vencido".
/// El detalle completo (fechas, días de retraso, condición) va en el detalle del
/// préstamo.
String textoCumplimiento(PrestamoResumen p) {
  switch (cumplimientoDe(p)) {
    case Cumplimiento.aTiempo:
      return 'A tiempo';
    case Cumplimiento.tarde:
      // Los días de retraso van en el detalle del préstamo.
      return 'Tardío';
    case Cumplimiento.enPlazo:
      final dias = p.diasRestantes;
      if (dias == null) return 'En plazo';
      return dias == 1 ? 'Queda 1 día' : 'Quedan ${_dias(dias)}';
    case Cumplimiento.porVencer:
      return (p.diasRestantes ?? 0) <= 0 ? 'Vence hoy' : 'Vence mañana';
    case Cumplimiento.retrasado:
      // Los días de retraso van en el detalle del préstamo.
      return 'Vencido';
    case Cumplimiento.roboExtravio:
      return 'Robo/extravío';
    case Cumplimiento.desconocido:
      return '—';
  }
}

/// Texto de una tarjeta de "Equipo no devuelto" (Figma): "Se entrega hoy",
/// "Se entrega mañana", "Retraso de X días" o, si venció hoy mismo,
/// "Retraso de X horas". Vacío en los demás estados. [ahora] solo se usa en pruebas.
String textoPendiente(PrestamoResumen p, {DateTime? ahora}) {
  switch (p.seguimiento) {
    case SeguimientoPrestamo.proximoAVencer:
      final dias = p.diasRestantes ?? 0;
      return dias <= 0 ? 'Se entrega hoy' : 'Se entrega mañana';
    case SeguimientoPrestamo.vencido:
      final dias = p.diasRetraso;
      if (dias != null && dias > 0) return 'Retraso de ${_dias(dias)}';
      // Vencido el mismo día, pasada la hora: el servidor manda 0 días de retraso,
      // así que se muestran las horas que lleva vencido.
      final prevista = DateTime.tryParse(p.fechaPrevista ?? '');
      if (prevista == null) return 'Vencido';
      return 'Retraso de ${textoHoras((ahora ?? DateTime.now()).difference(prevista))}';
    default:
      return '';
  }
}

/// Duración de un retraso menor a un día: "3 horas", "1 hora" o "menos de 1 hora".
String textoHoras(Duration retraso) {
  final horas = retraso.inHours;
  if (horas < 1) return 'menos de 1 hora';
  return horas == 1 ? '1 hora' : '$horas horas';
}
