import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../alertas/presentacion/notificaciones_controlador.dart';
import '../../ventanilla/presentacion/entrega_controlador.dart'
    show relojProvider;
import '../../ventanilla/datos/dias_prestamo.dart' show aHoraDeHermosillo;
import '../datos/prestamo_detalle.dart';
import '../datos/prestamos_repositorio.dart';
import '../datos/robo_extravio.dart';
import 'historial_prestamos_controlador.dart';
import 'panel_prestamos_controlador.dart';
import 'prestamo_detalle_controlador.dart';

/// Mensajes de validación del formulario.
const mensajeFaltaTipo = 'Elige si fue robo o extravío.';
const mensajeFaltaFecha = 'Indica la fecha del incidente.';
const mensajeFechaFuturaIncidente =
    'La fecha del incidente no puede ser futura.';
const mensajeFechaAntesDelPrestamoIncidente =
    'La fecha del incidente no puede ser anterior al préstamo.';
const mensajeFaltaLugar = 'Indica dónde ocurrió el robo o extravío.';
const mensajeFaltaDescripcion = 'Describe lo ocurrido.';

/// Estado del formulario "Registrar robo / extravío" (AI-103).
class RegistroRoboExtravio {
  const RegistroRoboExtravio({
    this.tipo,
    this.fecha,
    this.hora,
    this.minuto,
    this.lugar = '',
    this.descripcion = '',
    this.confirmado = false,
    this.intentoEnviar = false,
    this.enviando = false,
    this.error,
    this.folio,
  });

  final TipoIncidente? tipo;

  /// Día del incidente.
  final DateTime? fecha;

  /// Hora del incidente; opcional.
  final int? hora;
  final int? minuto;
  final String lugar;
  final String descripcion;

  /// Casilla "Confirmo que revisé los datos...": la confirmación antes de enviar,
  /// porque el activo sale de los disponibles.
  final bool confirmado;
  final bool intentoEnviar;
  final bool enviando;

  /// Error del servidor o de conexión.
  final String? error;

  /// Folio ROB- cuando el reporte ya se registró.
  final String? folio;

  /// Caracteres que quedan de los 255 de la descripción (la declaración).
  int get restantesDescripcion => largoMaximoDeclaracion - descripcion.length;

  String? get errorTipo =>
      intentoEnviar && tipo == null ? mensajeFaltaTipo : null;
  String? get errorLugar =>
      intentoEnviar && lugar.trim().isEmpty ? mensajeFaltaLugar : null;
  String? get errorDescripcion => intentoEnviar && descripcion.trim().isEmpty
      ? mensajeFaltaDescripcion
      : null;

  RegistroRoboExtravio copyWith({
    TipoIncidente? tipo,
    DateTime? fecha,
    Object? hora = _sin,
    Object? minuto = _sin,
    String? lugar,
    String? descripcion,
    bool? confirmado,
    bool? intentoEnviar,
    bool? enviando,
    Object? error = _sin,
    String? folio,
  }) => RegistroRoboExtravio(
    tipo: tipo ?? this.tipo,
    fecha: fecha ?? this.fecha,
    hora: identical(hora, _sin) ? this.hora : hora as int?,
    minuto: identical(minuto, _sin) ? this.minuto : minuto as int?,
    lugar: lugar ?? this.lugar,
    descripcion: descripcion ?? this.descripcion,
    confirmado: confirmado ?? this.confirmado,
    intentoEnviar: intentoEnviar ?? this.intentoEnviar,
    enviando: enviando ?? this.enviando,
    error: identical(error, _sin) ? this.error : error as String?,
    folio: folio ?? this.folio,
  );
}

const _sin = Object();

/// HU9 E4 (AI-103): captura la declaración del robo o extravío, pide confirmación
/// y la envía; al terminar guarda el folio ROB- y recarga las listas de préstamos.
class ReportarRoboExtravioControlador extends Notifier<RegistroRoboExtravio> {
  @override
  RegistroRoboExtravio build() => const RegistroRoboExtravio();

  void elegirTipo(TipoIncidente tipo) => state = state.copyWith(tipo: tipo);
  void setFecha(DateTime dia) =>
      state = state.copyWith(fecha: DateTime(dia.year, dia.month, dia.day));
  void setHora(int? hora, int? minuto) =>
      state = state.copyWith(hora: hora, minuto: minuto);
  void setLugar(String texto) => state = state.copyWith(lugar: texto);
  void setDescripcion(String texto) =>
      state = state.copyWith(descripcion: texto);
  void setConfirmado(bool valor) => state = state.copyWith(confirmado: valor);

  /// Mensaje de la fecha: falta, es futura o es anterior al préstamo. Las mismas
  /// reglas aplican a la hora, si se capturó.
  ///
  /// La fecha y la hora capturadas son de Hermosillo, igual que valida la base. Por
  /// eso "ahora" y el préstamo se pasan a la hora de Hermosillo con
  /// [aHoraDeHermosillo] y no con la zona horaria del dispositivo: con la tableta en
  /// otra zona (por ejemplo UTC) "hoy" sería otro día y el servidor respondería 422.
  /// Todo se compara como valores de reloj de Hermosillo (marcados como UTC).
  String? errorFecha(PrestamoDetalle prestamo) {
    if (!state.intentoEnviar) return null;
    final dia = state.fecha;
    if (dia == null) return mensajeFaltaFecha;
    final momento = DateTime.utc(
      dia.year,
      dia.month,
      dia.day,
      state.hora ?? 0,
      state.minuto ?? 0,
    );
    final ahora = aHoraDeHermosillo(ref.read(relojProvider)());
    // Sin hora solo se compara el día; con hora, el momento exacto.
    final limiteFuturo = state.hora == null
        ? DateTime.utc(ahora.year, ahora.month, ahora.day)
        : ahora;
    if (momento.isAfter(limiteFuturo)) return mensajeFechaFuturaIncidente;
    final iso = DateTime.tryParse(prestamo.prestadoEn);
    if (iso != null) {
      final prestado = aHoraDeHermosillo(iso);
      final limite = state.hora == null
          ? DateTime.utc(prestado.year, prestado.month, prestado.day)
          : prestado;
      if (momento.isBefore(limite)) {
        return mensajeFechaAntesDelPrestamoIncidente;
      }
    }
    return null;
  }

  /// Valida y envía el reporte. Devuelve true si quedó registrado.
  Future<bool> registrar(PrestamoDetalle prestamo) async {
    if (state.enviando || state.folio != null || !state.confirmado) {
      return false;
    }
    state = state.copyWith(intentoEnviar: true, error: null);
    if (state.errorTipo != null ||
        errorFecha(prestamo) != null ||
        state.errorLugar != null ||
        state.errorDescripcion != null) {
      return false;
    }

    final declaracion = DeclaracionRoboExtravio(
      tipo: state.tipo!,
      fecha: state.fecha!,
      hora: state.hora,
      minuto: state.minuto,
      lugar: state.lugar,
      descripcion: state.descripcion,
    );

    state = state.copyWith(enviando: true);
    // Si el diálogo se cierra mientras se envía (por ejemplo con "atrás"), este
    // controlador se descarta (autoDispose) y su ref ya no se puede usar después
    // del await. El contenedor sí sigue vivo: con él se recargan las listas aunque
    // el diálogo ya no esté.
    final contenedor = ref.container;
    try {
      final folio = await ref
          .read(proveedorPrestamosRepositorio)
          .reportarRoboExtravio(prestamo.id, declaracion);
      // El préstamo se cerró y el activo salió de los disponibles.
      contenedor
        ..invalidate(panelPrestamosProvider)
        ..invalidate(equipoNoDevueltoProvider)
        ..invalidate(historialPrestamosProvider)
        ..invalidate(proveedorPrestamoDetalle(prestamo.id))
        // La campana deja de contar el aviso de vencido de este préstamo.
        ..invalidate(notificacionesProvider);
      if (ref.mounted) state = state.copyWith(enviando: false, folio: folio);
      return true;
    } on ErrorNegocio catch (e) {
      if (ref.mounted) {
        state = state.copyWith(enviando: false, error: e.mensaje);
      }
    } catch (_) {
      if (ref.mounted) {
        state = state.copyWith(
          enviando: false,
          error: 'No se pudo registrar el robo o extravío. Intenta de nuevo.',
        );
      }
    }
    return false;
  }
}

/// Se descarta al cerrar el diálogo (autoDispose): cada reporte empieza limpio.
final reportarRoboExtravioProvider =
    NotifierProvider.autoDispose<
      ReportarRoboExtravioControlador,
      RegistroRoboExtravio
    >(ReportarRoboExtravioControlador.new);
