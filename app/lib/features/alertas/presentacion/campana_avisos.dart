import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/tema/tema.dart';
import '../../prestamos/presentacion/widgets/prestamo_detalle_modal.dart';
import '../datos/notificacion.dart';
import 'notificaciones_controlador.dart';

/// Abre el detalle de un préstamo desde un aviso.
typedef AbrirDetallePrestamo = void Function(
  BuildContext context,
  int prestamoId,
);

/// Abre el detalle de un préstamo desde un aviso (HU10).
/// Por defecto abre el modal reutilizable `PrestamoDetalleModal` por id
/// (`GET /prestamos/:id`). Sigue siendo sobreescribible (tests, routing propio);
/// con `null`, tocar un aviso solo lo marca como leído.
final proveedorAbrirDetallePrestamo = Provider<AbrirDetallePrestamo?>(
  (ref) =>
      (context, prestamoId) =>
          showPrestamoDetalleModalPorId(context, id: prestamoId),
);

/// HU10 E4: campana del encabezado con el número de avisos sin leer. Al tocarla
/// se abre la lista de avisos.
class CampanaAvisos extends ConsumerWidget {
  const CampanaAvisos({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noLeidas = ref.watch(notificacionesProvider).value?.noLeidas ?? 0;

    return IconButton(
      tooltip: noLeidas == 0
          ? 'Notificaciones'
          : 'Notificaciones: $noLeidas sin leer',
      onPressed: () => mostrarAvisos(context),
      icon: Badge(
        isLabelVisible: noLeidas > 0,
        label: Text(noLeidas > 99 ? '99+' : '$noLeidas'),
        backgroundColor: Colores.peligro,
        child: Icon(
          noLeidas > 0
              ? Icons.notifications_active_outlined
              : Icons.notifications_none_outlined,
          color: Colores.textoEtiqueta,
        ),
      ),
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: Colores.bordeCampo),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// Abre la lista de avisos y la actualiza con lo más reciente del servidor.
Future<void> mostrarAvisos(BuildContext context) {
  ProviderScope.containerOf(
    context,
    listen: false,
  ).read(notificacionesProvider.notifier).recargar();
  return showDialog<void>(
    context: context,
    builder: (_) => const PanelAvisos(),
  );
}

/// Lista de avisos no leídos con "Marcar todas como leídas".
class PanelAvisos extends ConsumerStatefulWidget {
  const PanelAvisos({super.key});

  @override
  ConsumerState<PanelAvisos> createState() => _PanelAvisosState();
}

class _PanelAvisosState extends ConsumerState<PanelAvisos> {
  // Evita tocar dos veces mientras se marca un aviso.
  bool _enviando = false;
  String? _error;

  Future<void> _ejecutar(Future<void> Function() accion) async {
    if (_enviando) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await accion();
    } on ErrorNegocio catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } catch (_) {
      if (mounted) setState(() => _error = ErrorNegocio.mensajeInesperado);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  // Tocar un aviso lo marca como leído y, si ya existe la pantalla, abre el préstamo.
  Future<void> _abrir(Notificacion aviso) => _ejecutar(() async {
    await ref.read(notificacionesProvider.notifier).marcarLeida(aviso);
    final abrir = ref.read(proveedorAbrirDetallePrestamo);
    if (!mounted || abrir == null || !aviso.esDePrestamo) return;
    final navegador = Navigator.of(context);
    navegador.pop();
    abrir(navegador.context, aviso.referenciaId);
  });

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(notificacionesProvider);
    final avisos = estado.value?.notificaciones ?? const <Notificacion>[];

    final Widget contenido;
    if (estado.hasError) {
      contenido = _Mensaje(
        icono: Icons.error_outline,
        texto: estado.error is ErrorNegocio
            ? (estado.error! as ErrorNegocio).mensaje
            : ErrorNegocio.mensajeInesperado,
        accion: TextButton(
          onPressed: () => ref.read(notificacionesProvider.notifier).recargar(),
          child: const Text('Reintentar'),
        ),
      );
    } else if (!estado.hasValue) {
      contenido = const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    } else if (avisos.isEmpty) {
      contenido = const _Mensaje(
        icono: Icons.notifications_off_outlined,
        texto: 'No tienes avisos pendientes',
      );
    } else {
      contenido = Flexible(
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: avisos.length,
          separatorBuilder: (_, _) =>
              const Divider(height: 1, color: Colores.borde),
          itemBuilder: (_, i) => _FilaAviso(
            aviso: avisos[i],
            habilitado: !_enviando,
            onAbrir: () => _abrir(avisos[i]),
            onMarcarLeida: () => _ejecutar(
              () => ref
                  .read(notificacionesProvider.notifier)
                  .marcarLeida(avisos[i]),
            ),
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Avisos',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  if (avisos.isNotEmpty)
                    TextButton(
                      onPressed: _enviando
                          ? null
                          : () => _ejecutar(
                              ref
                                  .read(notificacionesProvider.notifier)
                                  .marcarTodas,
                            ),
                      child: const Text('Marcar todas como leídas'),
                    ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Colores.borde),
            if (_error != null)
              Container(
                color: Colores.peligroFondo,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colores.peligro),
                ),
              ),
            contenido,
          ],
        ),
      ),
    );
  }
}

class _FilaAviso extends StatelessWidget {
  const _FilaAviso({
    required this.aviso,
    required this.habilitado,
    required this.onAbrir,
    required this.onMarcarLeida,
  });

  final Notificacion aviso;
  final bool habilitado;
  final VoidCallback onAbrir;
  final VoidCallback onMarcarLeida;

  @override
  Widget build(BuildContext context) {
    final vencido = aviso.tipo == Notificacion.tipoPrestamoVencido;
    return ListTile(
      enabled: habilitado,
      onTap: onAbrir,
      minVerticalPadding: 12,
      contentPadding: const EdgeInsets.only(left: 20, right: 8),
      leading: CircleAvatar(
        backgroundColor: vencido ? Colores.peligroFondo : Colores.infoFondo,
        child: Icon(
          vencido ? Icons.warning_amber_rounded : Icons.notifications_outlined,
          color: vencido ? Colores.peligro : Colores.primario,
        ),
      ),
      title: Text(
        aviso.titulo,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 2),
          Text(
            aviso.mensaje,
            style: const TextStyle(color: Colores.textoEtiqueta),
          ),
          const SizedBox(height: 2),
          Text(
            fechaAvisoLegible(aviso.fechaAviso),
            style: const TextStyle(fontSize: 12, color: Colores.textoSuave),
          ),
        ],
      ),
      trailing: IconButton(
        tooltip: 'Marcar como leído',
        onPressed: habilitado ? onMarcarLeida : null,
        icon: const Icon(Icons.done, color: Colores.textoSuave),
      ),
    );
  }
}

class _Mensaje extends StatelessWidget {
  const _Mensaje({required this.icono, required this.texto, this.accion});

  final IconData icono;
  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icono, size: 40, color: Colores.deshabilitado),
          const SizedBox(height: 8),
          Text(
            texto,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colores.textoSuave),
          ),
          ?accion,
        ],
      ),
    );
  }
}

/// '2026-12-02' → '02/12/2026'. Si no viene en ese formato se muestra tal cual.
String fechaAvisoLegible(String fecha) {
  final partes = fecha.split('-');
  if (partes.length != 3) return fecha;
  return '${partes[2]}/${partes[1]}/${partes[0]}';
}
