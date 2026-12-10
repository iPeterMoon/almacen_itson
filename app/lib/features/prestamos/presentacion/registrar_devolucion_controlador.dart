import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../alertas/presentacion/notificaciones_controlador.dart';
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

/// Estado del formulario de devolución (AI-102).
class RegistroDevolucion {
  const RegistroDevolucion({
    this.condicion = CondicionDevolucion.buenEstado,
    this.descripcionDano = '',
    this.observaciones = '',
    this.firmaEntrega,
    this.firmaRecibe,
    this.intentoEnviar = false,
    this.enviando = false,
    this.error,
    this.resumen,
  });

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
    CondicionDevolucion? condicion,
    String? descripcionDano,
    String? observaciones,
    Object? firmaEntrega = _sin,
    Object? firmaRecibe = _sin,
    bool? intentoEnviar,
    bool? enviando,
    Object? error = _sin,
    ResumenDevolucion? resumen,
  }) => RegistroDevolucion(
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
    error: identical(error, _sin) ? this.error : error as String?,
    resumen: resumen ?? this.resumen,
  );
}

const _sin = Object();

/// HU9 (AI-102 y AI-104): dictamen físico, firmas y envío de la devolución; al
/// terminar arma el resumen y recarga las listas de préstamos. La fecha y hora de
/// la devolución no se captura: la registra el servidor al confirmar (HU9 E1).
class RegistrarDevolucionControlador extends Notifier<RegistroDevolucion> {
  @override
  RegistroDevolucion build() => const RegistroDevolucion();

  PrestamosRepositorio get _repo => ref.read(proveedorPrestamosRepositorio);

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

  /// Valida y envía la devolución. Devuelve true si quedó registrada.
  Future<bool> confirmar(PrestamoDetalle prestamo) async {
    if (state.enviando || state.resumen != null) return false;
    // El botón solo se habilita con las dos firmas; esto también lo cuida.
    if (!state.firmasCompletas) return false;
    state = state.copyWith(intentoEnviar: true, error: null);
    if (state.errorDescripcion != null) return false;

    state = state.copyWith(enviando: true);
    // Si el diálogo se cierra mientras se envía, este controlador se descarta
    // (autoDispose) y su ref ya no se puede usar después del await. El contenedor
    // sí sigue vivo: con él se recargan las listas aunque el diálogo ya no esté.
    final contenedor = ref.container;
    final reloj = ref.read(relojProvider);
    try {
      final resultado = await _repo.registrarDevolucion(
        prestamo.id,
        SolicitudDevolucion(
          condicion: state.condicion,
          descripcionDano: state.danado ? state.descripcionDano : null,
          observaciones: state.observaciones,
          firmaEntrega: state.firmaEntrega!,
          firmaRecibe: state.firmaRecibe!,
        ),
      );
      // La fecha y hora la registra el servidor y la manda en la respuesta. Si un
      // servidor anterior no la trae, se usa la hora del dispositivo, que es
      // prácticamente la misma.
      final devueltoEn =
          resultado.devueltoEn ?? reloj().toUtc().toIso8601String();
      final retraso = _retraso(resultado.diasRetraso, prestamo, devueltoEn);
      _recargarListas(contenedor, prestamo.id);
      if (ref.mounted) {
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
      }
      return true;
    } on ErrorNegocio catch (e) {
      if (ref.mounted) {
        state = state.copyWith(enviando: false, error: e.mensaje);
      }
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(
          enviando: false,
          error: 'No se pudo registrar la devolución. Intenta de nuevo.',
        );
      }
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
  void _recargarListas(ProviderContainer contenedor, int prestamoId) {
    contenedor
      ..invalidate(panelPrestamosProvider)
      ..invalidate(equipoNoDevueltoProvider)
      ..invalidate(historialPrestamosProvider)
      ..invalidate(proveedorPrestamoDetalle(prestamoId))
      // La campana deja de contar el aviso de vencido de este préstamo.
      ..invalidate(notificacionesProvider);
  }
}

/// Se descarta al cerrar el diálogo (autoDispose): cada devolución empieza limpia.
final registrarDevolucionProvider =
    NotifierProvider.autoDispose<
      RegistrarDevolucionControlador,
      RegistroDevolucion
    >(RegistrarDevolucionControlador.new);
