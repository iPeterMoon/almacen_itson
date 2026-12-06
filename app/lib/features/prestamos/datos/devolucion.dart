import 'dart:convert';
import 'dart:typed_data';

import 'prestamo_detalle.dart' show CondicionDevolucion;

/// Cuerpo de POST /prestamos/:id/devolucion (HU9 E1-E3): dictamen físico, firmas
/// de quien entrega (el trabajador) y de quien recibe (el almacenista). Las firmas
/// van en base64 en la misma petición; el servidor las sube al almacén de archivos.
class SolicitudDevolucion {
  const SolicitudDevolucion({
    required this.condicion,
    required this.firmaEntrega,
    required this.firmaRecibe,
    this.descripcionDano,
    this.observaciones,
    this.devueltoEn,
  });

  final CondicionDevolucion condicion;

  /// Fecha y hora de la devolución. null = el servidor usa la hora actual.
  final DateTime? devueltoEn;

  /// Obligatoria si la condición es [CondicionDevolucion.danado].
  final String? descripcionDano;
  final String? observaciones;

  /// PNG de la firma del trabajador que regresa el equipo.
  final Uint8List firmaEntrega;

  /// PNG de la firma del almacenista que lo recibe.
  final Uint8List firmaRecibe;

  Map<String, dynamic> toJson() {
    final descripcion = descripcionDano?.trim() ?? '';
    final notas = observaciones?.trim() ?? '';
    return {
      'condicion': condicion.api,
      // La descripción solo se manda si está dañado: en buen estado no aplica.
      if (condicion == CondicionDevolucion.danado && descripcion.isNotEmpty)
        'descripcionDano': descripcion,
      if (notas.isNotEmpty) 'observaciones': notas,
      // ISO 8601 en UTC; el servidor la guarda y calcula el retraso con ella.
      if (devueltoEn != null)
        'devueltoEn': devueltoEn!.toUtc().toIso8601String(),
      'firmaEntrega': base64Encode(firmaEntrega),
      'firmaRecibe': base64Encode(firmaRecibe),
    };
  }
}

/// Estado en que queda el activo después de la devolución.
enum EstadoActivoDevuelto {
  disponible('DISPONIBLE', 'Disponible'),
  enReparacion('EN_REPARACION', 'En reparación'),
  desconocido('', '—');

  const EstadoActivoDevuelto(this.api, this.etiqueta);
  final String api;
  final String etiqueta;

  static EstadoActivoDevuelto desdeApi(String? valor) => values.firstWhere(
    (e) => e.api == valor && e != desconocido,
    orElse: () => desconocido,
  );
}

/// Respuesta de POST /prestamos/:id/devolucion:
/// { devolucionId, folio, diasRetraso, estadoActivo }.
class ResultadoDevolucion {
  const ResultadoDevolucion({
    required this.devolucionId,
    required this.folio,
    required this.diasRetraso,
    required this.estadoActivo,
    this.devueltoEn,
  });

  final int devolucionId;

  /// DEV-AAAA-NNNN; lo genera la base.
  final String folio;

  /// Días de retraso en calendario de Hermosillo (0 si fue a tiempo o el mismo día).
  final int diasRetraso;
  final EstadoActivoDevuelto estadoActivo;

  /// Fecha y hora con que quedó registrada la devolución (ISO 8601). Si un
  /// servidor anterior no la manda, la app usa la fecha que envió.
  final String? devueltoEn;

  factory ResultadoDevolucion.fromJson(Map<String, dynamic> json) =>
      ResultadoDevolucion(
        devolucionId: (json['devolucionId'] as num?)?.toInt() ?? 0,
        folio: json['folio'] as String? ?? '',
        diasRetraso: (json['diasRetraso'] as num?)?.toInt() ?? 0,
        estadoActivo: EstadoActivoDevuelto.desdeApi(
          json['estadoActivo'] as String?,
        ),
        devueltoEn: json['devueltoEn'] as String?,
      );
}
