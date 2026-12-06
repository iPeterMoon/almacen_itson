import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signature/signature.dart';

import '../../../../core/tema/tema.dart';
import '../../../../core/validacion/limites_texto.dart';
import '../../../../core/validacion/sin_emojis.dart';
import '../../../../core/widgets/bloque_firma.dart';
import '../../../../core/widgets/componentes.dart';
import '../../../ventanilla/datos/boletas_repositorio.dart'
    show formatearHoraFecha;
import '../../../ventanilla/presentacion/entrega_controlador.dart'
    show almacenistaActualProvider, relojProvider;
import '../../datos/devolucion.dart';
import '../../datos/prestamo_detalle.dart';
import '../registrar_devolucion_controlador.dart';
import 'etiqueta_seguimiento.dart' show PildoraEstado;

/// Abre "Registrar devolución" (HU9) para un préstamo abierto. Al terminar muestra
/// el resumen en el mismo diálogo; "Volver a préstamos" lo cierra (las listas ya se
/// recargaron). No se cierra tocando fuera para no perder las firmas.
Future<void> mostrarRegistrarDevolucion(
  BuildContext context, {
  required PrestamoDetalle prestamo,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: const Color(0x66000000),
    builder: (_) => RegistrarDevolucionDialogo(prestamo: prestamo),
  );
}

/// AI-102: dictamen físico (buen estado o dañado con descripción), observaciones,
/// firmas del trabajador y del almacenista, y envío. AI-104: resumen con folio DEV-,
/// fecha y hora, retraso y nuevo estado del equipo.
class RegistrarDevolucionDialogo extends ConsumerStatefulWidget {
  const RegistrarDevolucionDialogo({super.key, required this.prestamo});

  final PrestamoDetalle prestamo;

  @override
  ConsumerState<RegistrarDevolucionDialogo> createState() =>
      _RegistrarDevolucionDialogoState();
}

class _RegistrarDevolucionDialogoState
    extends ConsumerState<RegistrarDevolucionDialogo> {
  late final SignatureController _entrega;
  late final SignatureController _recibe;

  // Igual que en la boleta: al terminar cada trazo se guarda la firma como PNG.
  SignatureController _crear(void Function(Uint8List?) guardar) {
    late final SignatureController c;
    c = SignatureController(
      penStrokeWidth: 2.5,
      penColor: Colores.texto,
      exportBackgroundColor: Colors.white,
      onDrawEnd: () async => guardar(await c.toPngBytes()),
    );
    return c;
  }

  @override
  void initState() {
    super.initState();
    final c = ref.read(registrarDevolucionProvider.notifier);
    _entrega = _crear(c.setFirmaEntrega);
    _recibe = _crear(c.setFirmaRecibe);
  }

  @override
  void dispose() {
    _entrega.dispose();
    _recibe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final resumen = ref.watch(
      registrarDevolucionProvider.select((e) => e.resumen),
    );
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: resumen == null
              ? _Formulario(
                  prestamo: widget.prestamo,
                  entrega: _entrega,
                  recibe: _recibe,
                )
              : _Resumen(prestamo: widget.prestamo, resumen: resumen),
        ),
      ),
    );
  }
}

class _Formulario extends ConsumerWidget {
  const _Formulario({
    required this.prestamo,
    required this.entrega,
    required this.recibe,
  });

  final PrestamoDetalle prestamo;
  final SignatureController entrega;
  final SignatureController recibe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(registrarDevolucionProvider);
    final c = ref.read(registrarDevolucionProvider.notifier);
    final almacenista = ref.watch(almacenistaActualProvider);

    final informacion = _InformacionGeneral(prestamo: prestamo);
    final dictamen = _Dictamen(estado: e, controlador: c);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Registrar devolución',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: Colores.texto,
          ),
        ),
        const SizedBox(height: 20),
        // Figma: información a la izquierda y el estado del equipo a la derecha. En
        // pantallas angostas van una debajo de la otra.
        LayoutBuilder(
          builder: (context, caja) => caja.maxWidth >= 560
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: informacion),
                    const SizedBox(width: 24),
                    Expanded(child: dictamen),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [informacion, const SizedBox(height: 20), dictamen],
                ),
        ),
        const SizedBox(height: 20),
        _CampoFechaDevolucion(prestamo: prestamo, estado: e, controlador: c),
        const SizedBox(height: 20),
        BloqueFirma(
          etiqueta: 'Entregado por:',
          nombre: prestamo.solicitante.nombre.trim().isEmpty
              ? '—'
              : prestamo.solicitante.nombre,
          controlador: entrega,
          alLimpiar: () => c.setFirmaEntrega(null),
        ),
        const SizedBox(height: 16),
        BloqueFirma(
          etiqueta: 'Recibido por:',
          nombre: almacenista.trim().isEmpty ? '—' : almacenista,
          controlador: recibe,
          alLimpiar: () => c.setFirmaRecibe(null),
        ),
        if (e.error != null) ...[
          const SizedBox(height: 16),
          AvisoCaja(tipo: TipoAviso.error, mensaje: e.error!),
        ],
        if (!e.firmasCompletas) ...[
          const SizedBox(height: 16),
          const Text(
            'Para confirmar, firman quien entrega y quien recibe el equipo.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colores.textoSuave),
          ),
        ],
        const SizedBox(height: 16),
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
                // Se habilita hasta que están las dos firmas, y se deshabilita
                // mientras se envía para no registrar dos veces.
                onPressed: !e.firmasCompletas || e.enviando
                    ? null
                    : () => c.confirmar(prestamo),
                child: e.enviando
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Confirmar devolución',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// "Fecha y hora de devolución" del Figma: empieza con la fecha y hora actuales y,
/// al tocarlo, se elige otro día (calendario) y otra hora (reloj). Solo permite
/// días entre el préstamo y hoy, igual que la base.
class _CampoFechaDevolucion extends ConsumerWidget {
  const _CampoFechaDevolucion({
    required this.prestamo,
    required this.estado,
    required this.controlador,
  });

  final PrestamoDetalle prestamo;
  final RegistroDevolucion estado;
  final RegistrarDevolucionControlador controlador;

  Future<void> _elegir(BuildContext context, WidgetRef ref) async {
    final ahora = ref.read(relojProvider)().toLocal();
    final actual = estado.devueltoEn.toLocal();
    final prestado = DateTime.tryParse(prestamo.prestadoEn)?.toLocal();
    final primero = prestado == null
        ? DateTime(ahora.year - 1)
        : DateTime(prestado.year, prestado.month, prestado.day);
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final dia = await showDatePicker(
      context: context,
      initialDate: actual.isAfter(hoy) ? hoy : actual,
      firstDate: primero.isAfter(hoy) ? hoy : primero,
      lastDate: hoy,
      helpText: 'Fecha de devolución',
    );
    if (dia == null || !context.mounted) return;
    final hora = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(actual),
      helpText: 'Hora de devolución',
    );
    if (hora == null) return;
    controlador.setDevueltoEn(
      DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Fecha y hora de devolución',
          style: TextStyle(fontSize: 13, color: Colores.textoSuave),
        ),
        const SizedBox(height: 6),
        Semantics(
          button: true,
          label: 'Cambiar fecha y hora de devolución',
          child: InkWell(
            key: const ValueKey('fechaDevolucion'),
            onTap: estado.enviando ? null : () => _elegir(context, ref),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: estado.errorFecha == null
                      ? Colores.bordeCampo
                      : Colores.peligro,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      formatearHoraFecha(
                        estado.devueltoEn.toUtc().toIso8601String(),
                      ),
                      style: const TextStyle(color: Colores.texto),
                    ),
                  ),
                  const Icon(
                    Icons.calendar_today_outlined,
                    color: Colores.textoSuave,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            estado.errorFecha ??
                'Se toma la fecha y hora actual; tócala para cambiarla.',
            style: TextStyle(
              fontSize: 12,
              color: estado.errorFecha == null
                  ? Colores.textoSuave
                  : Colores.peligro,
            ),
          ),
        ),
      ],
    );
  }
}

class _InformacionGeneral extends StatelessWidget {
  const _InformacionGeneral({required this.prestamo});

  final PrestamoDetalle prestamo;

  String _o(String s) => s.trim().isEmpty ? '—' : s;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
              _Dato('Herramienta', _o(prestamo.activo.nombre)),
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
      ],
    );
  }
}

/// Estado en que regresó el equipo, descripción del daño y observaciones.
class _Dictamen extends StatelessWidget {
  const _Dictamen({required this.estado, required this.controlador});

  final RegistroDevolucion estado;
  final RegistrarDevolucionControlador controlador;

  @override
  Widget build(BuildContext context) {
    final texto = [
      ...formattersSinEmojis,
      LengthLimitingTextInputFormatter(limiteComentario),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Subtitulo('Estado en que regresó el equipo'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final c in const [
              CondicionDevolucion.buenEstado,
              CondicionDevolucion.danado,
            ])
              _OpcionCondicion(
                condicion: c,
                seleccionada: estado.condicion == c,
                onTap: () => controlador.elegirCondicion(c),
              ),
          ],
        ),
        if (estado.danado) ...[
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('descripcionDano'),
            onChanged: controlador.setDescripcionDano,
            inputFormatters: texto,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: 'Descripción del daño *',
              hintText: 'Describe el defecto o la falla',
              errorText: estado.errorDescripcion,
              alignLabelWithHint: true,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('observaciones'),
          onChanged: controlador.setObservaciones,
          inputFormatters: texto,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'Observaciones (opcional)',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }
}

/// Texto de cada condición en la pantalla de devolución, como en el Figma:
/// "Funcional" (BUEN_ESTADO) o "Dañado". El detalle del préstamo sigue mostrando
/// "Buen estado" en la condición de la devolución.
String etiquetaCondicionDevolucion(CondicionDevolucion c) => switch (c) {
  CondicionDevolucion.buenEstado => 'Funcional',
  _ => c.etiqueta,
};

/// Opción de radio del Figma ("○ Funcional  ○ Dañado"), con área táctil de 48 px.
class _OpcionCondicion extends StatelessWidget {
  const _OpcionCondicion({
    required this.condicion,
    required this.seleccionada,
    required this.onTap,
  });

  final CondicionDevolucion condicion;
  final bool seleccionada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: seleccionada,
      label: etiquetaCondicionDevolucion(condicion),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  seleccionada
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: seleccionada ? Colores.primario : Colores.textoSuave,
                ),
                const SizedBox(width: 6),
                Text(etiquetaCondicionDevolucion(condicion)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// AI-104: resumen al terminar la devolución.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.prestamo, required this.resumen});

  final PrestamoDetalle prestamo;
  final ResumenDevolucion resumen;

  @override
  Widget build(BuildContext context) {
    final (fondoEstado, colorEstado) = switch (resumen.estadoActivo) {
      EstadoActivoDevuelto.disponible => (
        Colores.exitoFondo,
        Colores.exitoOscuro,
      ),
      EstadoActivoDevuelto.enReparacion => (
        Colores.avisoFondo,
        Colores.avisoTexto,
      ),
      EstadoActivoDevuelto.desconocido => (
        Colores.encabezadoTabla,
        Colores.textoEtiqueta,
      ),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.check_circle, color: Colores.exito, size: 48),
        const SizedBox(height: 12),
        const Text(
          'Devolución registrada',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w700,
            color: Colores.texto,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'El préstamo ${prestamo.folio} quedó cerrado.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colores.textoSuave),
        ),
        const SizedBox(height: 20),
        _FilaResumen('Folio de devolución', Text(resumen.folio, style: _valor)),
        _FilaResumen(
          'Activo',
          Text(
            '${prestamo.activo.codigo} · ${prestamo.activo.nombre}',
            style: _valor,
          ),
        ),
        _FilaResumen(
          'Fecha y hora de devolución',
          Text(formatearHoraFecha(resumen.devueltoEn), style: _valor),
        ),
        _FilaResumen(
          'Retraso',
          PildoraEstado(
            texto: resumen.retraso,
            fondo: resumen.conRetraso ? Colores.tardeFondo : Colores.exitoFondo,
            color: resumen.conRetraso
                ? Colores.tardeTexto
                : Colores.exitoOscuro,
          ),
        ),
        _FilaResumen(
          'Nuevo estado del equipo',
          PildoraEstado(
            texto: resumen.estadoActivo.etiqueta,
            fondo: fondoEstado,
            color: colorEstado,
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

class _FilaResumen extends StatelessWidget {
  const _FilaResumen(this.etiqueta, this.valor);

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
      padding: const EdgeInsets.symmetric(vertical: 8),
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
