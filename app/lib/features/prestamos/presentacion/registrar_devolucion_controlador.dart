import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../ventanilla/presentacion/entrega_controlador.dart'
    show relojProvider;
import '../datos/devolucion.dart';
import '../datos/prestamo.dart' show textoHoras;
import '../datos/prestamo_detalle.dart';
import '../datos/prestamos_repositorio.dart';
import 'historial_prestamos_controlador.dart';
import 'panel_prestamos_controlador.dart';
import 'prestamo_detalle_controlador.dart';

/// Lo que se muestra al terminar la devolución (AI-104).
class ResumenDevolucion {
  const ResumenDevolucion({
    required this.folio,
    required this.devueltoEn,
    required this.retraso,
    required this.conRetraso,
    required this.estadoActivo,
  });

  /// Folio DEV- que generó la base.
  final String folio;

  /// Fecha y hora de la devolución (ISO 8601).
  final String devueltoEn;

  /// "A tiempo", "Retraso de 2 días" o, si fue el mismo día, "Retraso de 3 horas".
  final String retraso;
  final bool conRetraso;

  /// Disponible o En reparación.
  final EstadoActivoDevuelto estadoActivo;
}

/// Mensajes de validación (los mismos que manda el servidor).
const mensajeFaltaDescripcion = 'Describe el daño o la falla.';
const mensajeFechaFutura = 'La fecha de devolución no puede ser futura.';
const mensajeFechaAntesDelPrestamo =
    'La fecha de devolución no puede ser anterior al préstamo.';

/// Estado del formulario de devolución (AI-102).
class RegistroDevolucion {
  const RegistroDevolucion({
    required this.devueltoEn,
    this.condicion = CondicionDevolucion.buenEstado,
    this.descripcionDano = '',
    this.observaciones = '',
    this.firmaEntrega,
    this.firmaRecibe,
    this.intentoEnviar = false,
    this.enviando = false,
    this.errorFecha,
    this.error,
    this.resumen,
  });

  /// Fecha y hora de la devolución. Empieza con la actual y se puede cambiar.
  final DateTime devueltoEn;

  final CondicionDevolucion condicion;
  final String descripcionDano;
  final String observaciones;

  /// Firma (PNG) del trabajador que regresa el equipo.
  final Uint8List? firmaEntrega;

  /// Firma (PNG) del almacenista que recibe el equipo.
  final Uint8List? firmaRecibe;

  /// true después de tocar "Confirmar devolución": desde ahí se muestran los
  /// mensajes de los campos que faltan.
  final bool intentoEnviar;
  final bool enviando;

  /// Fecha de devolución futura o anterior al préstamo.
  final String? errorFecha;

  /// Error del servidor o de conexión.
  final String? error;

  /// No es null cuando la devolución ya se registró.
  final ResumenDevolucion? resumen;

  bool get danado => condicion == CondicionDevolucion.danado;

  /// Las dos firmas están capturadas: solo así se habilita "Confirmar devolución".
  bool get firmasCompletas => firmaEntrega != null && firmaRecibe != null;

  String? get errorDescripcion =>
      intentoEnviar && danado && descripcionDano.trim().isEmpty
      ? mensajeFaltaDescripcion
      : null;

  RegistroDevolucion copyWith({
    DateTime? devueltoEn,
    CondicionDevolucion? condicion,
    String? descripcionDano,
    String? observaciones,
    Object? firmaEntrega = _sin,
    Object? firmaRecibe = _sin,
    bool? intentoEnviar,
    bool? enviando,
    Object? errorFecha = _sin,
    Object? error = _sin,
    ResumenDevolucion? resumen,
  }) => RegistroDevolucion(
    devueltoEn: devueltoEn ?? this.devueltoEn,
    condicion: condicion ?? this.condicion,
    descripcionDano: descripcionDano ?? this.descripcionDano,
    observaciones: observaciones ?? this.observaciones,
    firmaEntrega: identical(firmaEntrega, _sin)
        ? this.firmaEntrega
        : firmaEntrega as Uint8List?,
    firmaRecibe: identical(firmaRecibe, _sin)
        ? this.firmaRecibe
        : firmaRecibe as Uint8List?,
    intentoEnviar: intentoEnviar ?? this.intentoEnviar,
    enviando: enviando ?? this.enviando,
    errorFecha: identical(errorFecha, _sin)
        ? this.errorFecha
        : errorFecha as String?,
    error: identical(error, _sin) ? this.error : error as String?,
    resumen: resumen ?? this.resumen,
  );
}

const _sin = Object();

/// HU9 (AI-102 y AI-104): dictamen físico, fecha y hora, firmas y envío de la
/// devolución; al terminar arma el resumen y recarga las listas de préstamos.
class RegistrarDevolucionControlador extends Notifier<RegistroDevolucion> {
  @override
  RegistroDevolucion build() =>
      // La fecha y hora se toman automáticamente al abrir el formulario.
      RegistroDevolucion(devueltoEn: _ahora());

  PrestamosRepositorio get _repo => ref.read(proveedorPrestamosRepositorio);
  DateTime _ahora() => ref.read(relojProvider)();

  void elegirCondicion(CondicionDevolucion condicion) =>
      state = state.copyWith(condicion: condicion);
  void setDescripcionDano(String texto) =>
      state = state.copyWith(descripcionDano: texto);
  void setObservaciones(String texto) =>
      state = state.copyWith(observaciones: texto);
  void setFirmaEntrega(Uint8List? png) =>
      state = state.copyWith(firmaEntrega: png);
  void setFirmaRecibe(Uint8List? png) =>
      state = state.copyWith(firmaRecibe: png);

  /// Cambia la fecha y hora de la devolución.
  void setDevueltoEn(DateTime fecha) =>
      state = state.copyWith(devueltoEn: fecha, errorFecha: null);

  // Las mismas reglas que la base: no futura (con un minuto de tolerancia por
  // diferencia de relojes) ni anterior al préstamo.
  String? _validarFecha(PrestamoDetalle prestamo) {
    final fecha = state.devueltoEn;
    if (fecha.isAfter(_ahora().add(const Duration(minutes: 1)))) {
      return mensajeFechaFutura;
    }
    final prestado = DateTime.tryParse(prestamo.prestadoEn);
    if (prestado != null && fecha.isBefore(prestado)) {
      return mensajeFechaAntesDelPrestamo;
    }
    return null;
  }

  /// Valida y envía la devolución. Devuelve true si quedó registrada.
  Future<bool> confirmar(PrestamoDetalle prestamo) async {
    if (state.enviando || state.resumen != null) return false;
    // El botón solo se habilita con las dos firmas; esto también lo cuida.
    if (!state.firmasCompletas) return false;
    final errorFecha = _validarFecha(prestamo);
    state = state.copyWith(
      intentoEnviar: true,
      errorFecha: errorFecha,
      error: null,
    );
    if (state.errorDescripcion != null || errorFecha != null) return false;

    state = state.copyWith(enviando: true);
    try {
      final resultado = await _repo.registrarDevolucion(
        prestamo.id,
        SolicitudDevolucion(
          condicion: state.condicion,
          descripcionDano: state.danado ? state.descripcionDano : null,
          observaciones: state.observaciones,
          devueltoEn: state.devueltoEn,
          firmaEntrega: state.firmaEntrega!,
          firmaRecibe: state.firmaRecibe!,
        ),
      );
      // El servidor responde con la fecha y hora con que quedó registrada; si no la
      // trae, es la que se mandó.
      final devueltoEn =
          resultado.devueltoEn ?? state.devueltoEn.toUtc().toIso8601String();
      final retraso = _retraso(resultado.diasRetraso, prestamo, devueltoEn);
      state = state.copyWith(
        enviando: false,
        resumen: ResumenDevolucion(
          folio: resultado.folio,
          devueltoEn: devueltoEn,
          retraso: retraso ?? 'A tiempo',
          conRetraso: retraso != null,
          estadoActivo: resultado.estadoActivo,
        ),
      );
      _recargarListas(prestamo.id);
      return true;
    } on ErrorNegocio catch (e) {
      state = state.copyWith(enviando: false, error: e.mensaje);
    } catch (_) {
      state = state.copyWith(
        enviando: false,
        error: 'No se pudo registrar la devolución. Intenta de nuevo.',
      );
    }
    return false;
  }

  // "Retraso de X días" con los días del servidor. Con 0 días pero entregado
  // después de la hora prevista (mismo día), "Retraso de X horas". null = a tiempo.
  String? _retraso(int dias, PrestamoDetalle p, String devueltoEn) {
    if (dias > 0) return 'Retraso de ${dias == 1 ? '1 día' : '$dias días'}';
    final prevista = DateTime.tryParse(p.fechaPrevista);
    final devuelto = DateTime.tryParse(devueltoEn);
    if (prevista == null || devuelto == null || !devuelto.isAfter(prevista)) {
      return null;
    }
    return 'Retraso de ${textoHoras(devuelto.difference(prevista))}';
  }

  // El préstamo ya no está activo: el panel, "Equipo no devuelto", el historial y
  // el detalle se vuelven a pedir.
  void _recargarListas(int prestamoId) {
    ref
      ..invalidate(panelPrestamosProvider)
      ..invalidate(equipoNoDevueltoProvider)
      ..invalidate(historialPrestamosProvider)
      ..invalidate(proveedorPrestamoDetalle(prestamoId));
  }
}

/// Se descarta al cerrar el diálogo (autoDispose): cada devolución empieza limpia.
final registrarDevolucionProvider =
    NotifierProvider.autoDispose<
      RegistrarDevolucionControlador,
      RegistroDevolucion
    >(RegistrarDevolucionControlador.new);
