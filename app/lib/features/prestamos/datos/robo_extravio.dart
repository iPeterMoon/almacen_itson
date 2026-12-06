/// Máximo de caracteres de la declaración (descripción del incidente) que acepta
/// el servidor y la base.
const largoMaximoDeclaracion = 255;

/// Máximo de caracteres del lugar del incidente (CHECK de la base).
const largoMaximoLugar = 100;

/// Tipo de incidente del Figma, como lo guarda el servidor.
enum TipoIncidente {
  robo('ROBO', 'Robo'),
  extravio('EXTRAVIO', 'Extravío');

  const TipoIncidente(this.api, this.etiqueta);
  final String api;
  final String etiqueta;

  /// null si el valor no viene o es desconocido (reportes anteriores a AI-103).
  static TipoIncidente? desdeApi(String? valor) {
    for (final t in values) {
      if (t.api == valor) return t;
    }
    return null;
  }
}

String _dos(int n) => n.toString().padLeft(2, '0');

/// "02:30 p.m.", como el resto de la app.
String horaLegible(int hora, int minuto) {
  final hora12 = hora % 12 == 0 ? 12 : hora % 12;
  return '${_dos(hora12)}:${_dos(minuto)} ${hora < 12 ? 'a.m.' : 'p.m.'}';
}

/// Cuerpo de POST /prestamos/:id/robo-extravio (HU9 E4, AI-103): la declaración
/// del trabajador y los datos del incidente del Figma.
class DeclaracionRoboExtravio {
  const DeclaracionRoboExtravio({
    required this.tipo,
    required this.fecha,
    required this.lugar,
    required this.descripcion,
    this.hora,
    this.minuto,
  });

  final TipoIncidente tipo;

  /// Día del incidente (sin hora).
  final DateTime fecha;

  /// Hora del incidente; opcional.
  final int? hora;
  final int? minuto;
  final String lugar;

  /// Lo que declara el trabajador; se manda como `declaracion`.
  final String descripcion;

  Map<String, dynamic> toJson() => {
    'declaracion': descripcion.trim(),
    'tipo': tipo.api,
    // AAAA-MM-DD y HH:MM (24 h), como los pide el servidor.
    'fechaIncidente': '${fecha.year}-${_dos(fecha.month)}-${_dos(fecha.day)}',
    if (hora != null) 'horaIncidente': '${_dos(hora!)}:${_dos(minuto ?? 0)}',
    'lugar': lugar.trim(),
  };
}
