import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/tema/tema.dart';
import '../../../../core/validacion/sin_emojis.dart';
import '../../../../core/widgets/componentes.dart';
import '../../../ventanilla/datos/boletas_repositorio.dart'
    show formatearHoraFecha;
import '../../../ventanilla/datos/dias_prestamo.dart' show aHoraDeHermosillo;
import '../../../ventanilla/presentacion/entrega_controlador.dart'
    show relojProvider;
import '../../datos/prestamo_detalle.dart';
import '../../datos/robo_extravio.dart';
import '../reportar_robo_extravio_controlador.dart';
import 'etiqueta_seguimiento.dart' show PildoraEstado;

/// Abre "Registrar robo / extravío" (HU9 E4) para un préstamo abierto. Al terminar
/// muestra el folio ROB- en el mismo diálogo. No se cierra tocando fuera para no
/// perder lo capturado.
Future<void> mostrarReportarRoboExtravio(
  BuildContext context, {
  required PrestamoDetalle prestamo,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: const Color(0x66000000),
    builder: (_) => ReportarRoboExtravioDialogo(prestamo: prestamo),
  );
}

/// AI-103: declaración del trabajador (tipo, fecha, lugar y descripción),
/// confirmación antes de enviar y folio ROB- al terminar.
class ReportarRoboExtravioDialogo extends ConsumerWidget {
  const ReportarRoboExtravioDialogo({super.key, required this.prestamo});

  final PrestamoDetalle prestamo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folio = ref.watch(
      reportarRoboExtravioProvider.select((e) => e.folio),
    );
    final enviando = ref.watch(
      reportarRoboExtravioProvider.select((e) => e.enviando),
    );
    // Mientras se envía no se puede cerrar ni con "atrás" (Android o navegador):
    // así el reporte termina con su folio a la vista.
    return PopScope(
      canPop: !enviando,
      child: Dialog(
        backgroundColor: Colors.white,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: folio == null
                ? _Formulario(prestamo: prestamo)
                : _Resultado(prestamo: prestamo, folio: folio),
          ),
        ),
      ),
    );
  }
}

class _Formulario extends ConsumerWidget {
  const _Formulario({required this.prestamo});

  final PrestamoDetalle prestamo;

  String _o(String s) => s.trim().isEmpty ? '—' : s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(reportarRoboExtravioProvider);
    final c = ref.read(reportarRoboExtravioProvider.notifier);
    final sinEmojis = formattersSinEmojis;

    final tipo = _Campo(
      etiqueta: 'Tipo de incidente',
      requerido: true,
      error: e.errorTipo,
      child: Row(
        children: [
          for (final t in TipoIncidente.values) ...[
            if (t != TipoIncidente.values.first) const SizedBox(width: 8),
            Expanded(
              child: _OpcionTipo(
                tipo: t,
                seleccionada: e.tipo == t,
                onTap: () => c.elegirTipo(t),
              ),
            ),
          ],
        ],
      ),
    );
    final fecha = _Campo(
      etiqueta: 'Fecha del incidente',
      requerido: true,
      error: c.errorFecha(prestamo),
      child: _CampoSelector(
        key: const ValueKey('fechaIncidente'),
        texto: e.fecha == null
            ? null
            : '${e.fecha!.day.toString().padLeft(2, '0')}/'
                  '${e.fecha!.month.toString().padLeft(2, '0')}/${e.fecha!.year}',
        hint: 'dd/mm/aaaa',
        icono: Icons.calendar_today_outlined,
        onTap: () => _elegirFecha(context, ref),
      ),
    );
    final hora = _Campo(
      etiqueta: 'Hora',
      child: _CampoSelector(
        key: const ValueKey('horaIncidente'),
        texto: e.hora == null ? null : horaLegible(e.hora!, e.minuto ?? 0),
        hint: 'hh:mm',
        icono: Icons.schedule,
        onTap: () => _elegirHora(context, ref),
        onLimpiar: e.hora == null ? null : () => c.setHora(null, null),
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Registrar robo / extravío',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: Colores.texto,
          ),
        ),
        const SizedBox(height: 20),
        const _Subtitulo('Información general'),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colores.filaAlterna,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _Dato('Código de activo', _o(prestamo.activo.codigo)),
              _Dato('Equipo', _o(prestamo.activo.nombre)),
              _Dato('Modelo', _o(prestamo.activo.modelo)),
              _Dato('Número de serie', _o(prestamo.activo.numeroSerie)),
              _Dato('Solicitante', _o(prestamo.solicitante.nombre)),
              _Dato(
                'Fecha y hora de préstamo',
                prestamo.prestadoEn.isEmpty
                    ? '—'
                    : formatearHoraFecha(prestamo.prestadoEn),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const _Subtitulo('Datos del incidente'),
        const SizedBox(height: 2),
        const Text(
          'Selecciona el tipo de incidente y completa la información disponible.',
          style: TextStyle(fontSize: 12.5, color: Colores.textoSuave),
        ),
        const SizedBox(height: 16),
        // Figma: tipo, fecha y hora en una fila; en pantallas angostas se apilan.
        LayoutBuilder(
          builder: (context, caja) => caja.maxWidth >= 560
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 4, child: tipo),
                    const SizedBox(width: 12),
                    Expanded(flex: 4, child: fecha),
                    const SizedBox(width: 12),
                    Expanded(flex: 4, child: hora),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    tipo,
                    const SizedBox(height: 16),
                    fecha,
                    const SizedBox(height: 16),
                    hora,
                  ],
                ),
        ),
        const SizedBox(height: 16),
        _Campo(
          etiqueta: 'Lugar del incidente',
          requerido: true,
          child: TextField(
            key: const ValueKey('lugarIncidente'),
            onChanged: c.setLugar,
            inputFormatters: [
              ...sinEmojis,
              LengthLimitingTextInputFormatter(largoMaximoLugar),
            ],
            decoration: InputDecoration(
              hintText: 'Indica dónde ocurrió el robo o extravío',
              errorText: e.errorLugar,
            ),
          ),
        ),
        const SizedBox(height: 16),
        _Campo(
          etiqueta: 'Descripción del incidente',
          requerido: true,
          child: TextField(
            key: const ValueKey('descripcionIncidente'),
            onChanged: c.setDescripcion,
            inputFormatters: [
              ...sinEmojis,
              LengthLimitingTextInputFormatter(largoMaximoDeclaracion),
            ],
            minLines: 3,
            maxLines: 5,
            decoration: InputDecoration(
              hintText:
                  'Describe lo ocurrido y las circunstancias del incidente',
              errorText: e.errorDescripcion,
              // Lo que queda de los 255 caracteres de la declaración.
              helperText: 'Quedan ${e.restantesDescripcion} caracteres',
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Confirmación antes de enviar: el activo sale de los disponibles.
        CheckboxListTile(
          key: const ValueKey('confirmarRobo'),
          value: e.confirmado,
          onChanged: e.enviando ? null : (v) => c.setConfirmado(v ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: const Text(
            'Confirmo que revisé los datos y deseo registrar este activo como '
            'robo / extravío.',
            style: TextStyle(fontSize: 13.5, color: Colores.texto),
          ),
        ),
        const SizedBox(height: 8),
        const AvisoCaja(
          tipo: TipoAviso.advertencia,
          titulo: 'Antes de confirmar',
          mensaje:
              'Al registrar, el activo se marcará como robo / extravío para '
              'continuar el proceso administrativo.',
        ),
        if (e.error != null) ...[
          const SizedBox(height: 12),
          AvisoCaja(tipo: TipoAviso.error, mensaje: e.error!),
        ],
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: OutlinedButton(
                onPressed: e.enviando
                    ? null
                    : () => Navigator.of(context).pop(),
                child: const Text('Cancelar'),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 5,
              child: FilledButton(
                // Se habilita al marcar la confirmación; deshabilitado mientras se
                // envía para no reportar dos veces.
                onPressed: !e.confirmado || e.enviando
                    ? null
                    : () => c.registrar(prestamo),
                child: e.enviando
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Registrar robo / extravío',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // Solo días entre el préstamo y hoy, contados en hora de Hermosillo (como la
  // base), no con la zona horaria del dispositivo.
  Future<void> _elegirFecha(BuildContext context, WidgetRef ref) async {
    final c = ref.read(reportarRoboExtravioProvider.notifier);
    final ahora = aHoraDeHermosillo(ref.read(relojProvider)());
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final iso = DateTime.tryParse(prestamo.prestadoEn);
    final prestado = iso == null ? null : aHoraDeHermosillo(iso);
    var primero = prestado == null
        ? DateTime(ahora.year - 1)
        : DateTime(prestado.year, prestado.month, prestado.day);
    if (primero.isAfter(hoy)) primero = hoy;
    final actual = ref.read(reportarRoboExtravioProvider).fecha ?? hoy;
    final dia = await showDatePicker(
      context: context,
      initialDate: actual.isBefore(primero) ? primero : actual,
      firstDate: primero,
      lastDate: hoy,
      helpText: 'Fecha del incidente',
    );
    if (dia != null) c.setFecha(dia);
  }

  Future<void> _elegirHora(BuildContext context, WidgetRef ref) async {
    final c = ref.read(reportarRoboExtravioProvider.notifier);
    final e = ref.read(reportarRoboExtravioProvider);
    final hora = await showTimePicker(
      context: context,
      // Por defecto, la hora actual de Hermosillo.
      initialTime: e.hora == null
          ? TimeOfDay.fromDateTime(aHoraDeHermosillo(ref.read(relojProvider)()))
          : TimeOfDay(hour: e.hora!, minute: e.minuto ?? 0),
      helpText: 'Hora del incidente',
      // El español de México usa reloj de 24 horas; la app muestra las horas con
      // a.m./p.m., así que el reloj se abre igual que ellas.
      builder: (context, reloj) => Localizations.override(
        context: context,
        locale: const Locale('es', 'US'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: reloj,
      ),
    );
    if (hora != null) c.setHora(hora.hour, hora.minute);
  }
}

/// Resultado: el reporte quedó registrado con su folio ROB-.
class _Resultado extends StatelessWidget {
  const _Resultado({required this.prestamo, required this.folio});

  final PrestamoDetalle prestamo;
  final String folio;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.check_circle, color: Colores.exito, size: 48),
        const SizedBox(height: 12),
        const Text(
          'Robo / extravío registrado',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: Colores.texto,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'El préstamo ${prestamo.folio} quedó cerrado y el activo salió de los '
          'disponibles.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colores.textoSuave),
        ),
        const SizedBox(height: 20),
        _FilaResultado(
          'Folio del reporte',
          Text(folio.isEmpty ? '—' : folio, style: _valor),
        ),
        _FilaResultado(
          'Activo',
          Text(
            '${prestamo.activo.codigo} · ${prestamo.activo.nombre}',
            style: _valor,
          ),
        ),
        _FilaResultado(
          'Solicitante',
          Text(prestamo.solicitante.nombre, style: _valor),
        ),
        const _FilaResultado(
          'Nuevo estado del equipo',
          // Gris, como robo/extravío en el resto de las pantallas.
          PildoraEstado(
            texto: 'Robo / extravío',
            fondo: Colores.encabezadoTabla,
            color: Colores.textoEtiqueta,
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220),
            child: FilledButton(
              // Las listas de préstamos ya se recargaron al registrar.
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Volver a préstamos',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

const _valor = TextStyle(
  fontSize: 13,
  fontWeight: FontWeight.w600,
  color: Colores.texto,
);

/// Etiqueta en negritas (con * roja si es obligatoria), el control y su error.
class _Campo extends StatelessWidget {
  const _Campo({
    required this.etiqueta,
    required this.child,
    this.requerido = false,
    this.error,
  });

  final String etiqueta;
  final Widget child;
  final bool requerido;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            text: etiqueta,
            children: [
              if (requerido)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(color: Colores.peligro),
                ),
            ],
          ),
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: Colores.texto,
          ),
        ),
        const SizedBox(height: 8),
        child,
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              error!,
              style: const TextStyle(fontSize: 12, color: Colores.peligro),
            ),
          ),
      ],
    );
  }
}

/// Opción "○ Robo" / "○ Extravío" del Figma: recuadro con radio, 48 px de alto.
class _OpcionTipo extends StatelessWidget {
  const _OpcionTipo({
    required this.tipo,
    required this.seleccionada,
    required this.onTap,
  });

  final TipoIncidente tipo;
  final bool seleccionada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: seleccionada,
      label: tipo.etiqueta,
      excludeSemantics: true,
      child: Material(
        color: seleccionada ? Colores.infoFondo : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: seleccionada ? Colores.primario : Colores.bordeCampo,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  seleccionada
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 18,
                  color: seleccionada ? Colores.primario : Colores.textoSuave,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    tipo.etiqueta,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colores.texto),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Campo que abre un selector (fecha u hora), con el ícono del Figma a la derecha.
class _CampoSelector extends StatelessWidget {
  const _CampoSelector({
    super.key,
    required this.texto,
    required this.hint,
    required this.icono,
    required this.onTap,
    this.onLimpiar,
  });

  final String? texto;
  final String hint;
  final IconData icono;
  final VoidCallback onTap;

  /// Si no es null, se muestra una "x" para quitar el valor (la hora es opcional).
  final VoidCallback? onLimpiar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 48,
        padding: const EdgeInsets.only(left: 12, right: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colores.bordeCampo),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                texto ?? hint,
                style: TextStyle(
                  color: texto == null ? Colores.deshabilitado : Colores.texto,
                ),
              ),
            ),
            if (onLimpiar != null)
              IconButton(
                tooltip: 'Quitar hora',
                onPressed: onLimpiar,
                icon: const Icon(Icons.close, size: 18),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(icono, size: 20, color: Colores.textoSuave),
              ),
          ],
        ),
      ),
    );
  }
}

class _FilaResultado extends StatelessWidget {
  const _FilaResultado(this.etiqueta, this.valor);

  final String etiqueta;
  final Widget valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colores.filaAlterna,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              etiqueta,
              style: const TextStyle(fontSize: 13, color: Colores.textoSuave),
            ),
          ),
          Expanded(child: valor),
        ],
      ),
    );
  }
}

class _Subtitulo extends StatelessWidget {
  const _Subtitulo(this.texto);
  final String texto;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: const TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: Colores.texto,
    ),
  );
}

class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor);
  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              etiqueta,
              style: const TextStyle(fontSize: 13, color: Colores.textoSuave),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              valor,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colores.texto,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
