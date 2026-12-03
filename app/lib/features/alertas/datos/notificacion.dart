// Aviso tal como lo devuelve GET /notificaciones (HU10 E4). Hoy el único tipo es
// PRESTAMO_VENCIDO, con referenciaTipo 'prestamos' y referenciaId = id del préstamo.
class Notificacion {
  const Notificacion({
    required this.id,
    required this.tipo,
    required this.titulo,
    required this.mensaje,
    required this.referenciaTipo,
    required this.referenciaId,
    required this.fechaAviso,
    required this.creadoEn,
    this.leidaEn,
  });

  static const tipoPrestamoVencido = 'PRESTAMO_VENCIDO';

  final int id;
  final String tipo;
  final String titulo;
  final String mensaje;
  final String referenciaTipo;
  final int referenciaId;
  // Día del aviso en Hermosillo, 'AAAA-MM-DD', tal como lo manda el servidor.
  final String fechaAviso;
  final String creadoEn;
  final String? leidaEn;

  /// true si el aviso apunta a un préstamo (se puede abrir su detalle).
  bool get esDePrestamo => referenciaTipo == 'prestamos';

  factory Notificacion.fromJson(Map<String, dynamic> json) => Notificacion(
        id: (json['id'] as num).toInt(),
        tipo: json['tipo'] as String,
        titulo: json['titulo'] as String,
        mensaje: json['mensaje'] as String,
        referenciaTipo: json['referenciaTipo'] as String,
        referenciaId: (json['referenciaId'] as num).toInt(),
        fechaAviso: json['fechaAviso'] as String,
        creadoEn: json['creadoEn'] as String,
        leidaEn: json['leidaEn'] as String?,
      );
}

/// Respuesta de GET /notificaciones: avisos no leídos (del más reciente al más
/// antiguo) y su conteo para el contador de la campana.
class NotificacionesDelUsuario {
  const NotificacionesDelUsuario({required this.notificaciones, required this.noLeidas});

  static const vacio = NotificacionesDelUsuario(notificaciones: [], noLeidas: 0);

  final List<Notificacion> notificaciones;
  final int noLeidas;

  factory NotificacionesDelUsuario.fromJson(Map<String, dynamic> json) {
    final lista = (json['notificaciones'] as List? ?? const [])
        .map((e) => Notificacion.fromJson(e as Map<String, dynamic>))
        .toList();
    return NotificacionesDelUsuario(
      notificaciones: lista,
      noLeidas: (json['noLeidas'] as num?)?.toInt() ?? lista.length,
    );
  }
}
