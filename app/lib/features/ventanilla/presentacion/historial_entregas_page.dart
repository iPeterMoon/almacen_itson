import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errores/error_negocio.dart';
import '../../../core/tema/tema.dart';
import '../../../core/widgets/barra_navegacion.dart';
import '../../../core/widgets/componentes.dart';
import '../datos/boletas_repositorio.dart';
import '../datos/historial_entregas_repositorio.dart';
import '../datos/modelos.dart';
import 'dialogos/dialogo_detalle_boleta.dart';
import 'exportar_historial_controlador.dart';
import 'historial_entregas_controlador.dart';
import 'ventanilla_rutas.dart';
import 'widgets/encabezado_ventanilla.dart';
import 'widgets/importar_entregas.dart';

/// HU11: pantalla principal de Ventanilla con el historial de entregas paginado,
/// el buscador por solicitante o folio, el filtro por fechas inline y el botón
/// "+ Nueva entrega".
class HistorialEntregasPage extends ConsumerStatefulWidget {
  const HistorialEntregasPage({super.key});

  static const encabezados = [
    'Folio',
    'Solicitante',
    'Dependencia',
    'Fecha y hora',
    'Supervisor',
  ];

  /// Espera desde la última tecla antes de consultar, igual que la búsqueda de materiales.
  static const esperaBusqueda = Duration(milliseconds: 300);

  @override
  ConsumerState<HistorialEntregasPage> createState() =>
      _HistorialEntregasPageState();
}

// Solo los caracteres que acepta el servidor en `q` (letras, números, espacios y
// . - / # '): así nunca se manda una búsqueda que respondería 400. Tampoco deja pasar emojis.
final _caracteresBusqueda = FilteringTextInputFormatter.allow(
  RegExp(r"[\p{L}\p{N} .\-/#']", unicode: true),
);

class _HistorialEntregasPageState extends ConsumerState<HistorialEntregasPage> {
  Timer? _espera;
  final _campo = TextEditingController();

  /// Sección del filtro de fechas visible. El botón del calendario la abre y la
  /// cierra; cerrarla también quita el filtro de fechas.
  bool _filtroAbierto = false;

  /// Filtrar por un periodo (Desde/Hasta) o por una sola fecha.
  _ModoFecha _modo = _ModoFecha.periodo;

  /// Campo cuyo calendario está abierto; null = calendario cerrado. El calendario se
  /// despliega dentro de la tarjeta: no abre otra pantalla ni diálogo.
  _CampoFecha? _editandoFecha;

  @override
  void dispose() {
    _espera?.cancel();
    _campo.dispose();
    super.dispose();
  }

  void _buscar(String texto) {
    _espera?.cancel();
    _espera = Timer(
      HistorialEntregasPage.esperaBusqueda,
      () => ref.read(historialEntregasProvider.notifier).buscar(texto),
    );
  }

  // La "x" del campo regresa al historial completo sin esperar.
  void _limpiar() {
    _espera?.cancel();
    _campo.clear();
    ref.read(historialEntregasProvider.notifier).buscar('');
  }

  String _formatoFecha(DateTime f) =>
      '${f.day.toString().padLeft(2, '0')}/'
      '${f.month.toString().padLeft(2, '0')}/${f.year}';

  void _elegirFecha(DateTime dia) {
    final notifier = ref.read(historialEntregasProvider.notifier);
    final elegida = DateTime(dia.year, dia.month, dia.day);
    switch (_editandoFecha) {
      case _CampoFecha.desde:
        final hasta = notifier.hasta;
        // Si el nuevo "Desde" pasa el "Hasta" actual, el rango se vuelve ese único día.
        notifier.filtrarPorFechas(
          elegida,
          hasta: hasta != null && elegida.isAfter(hasta) ? elegida : hasta,
        );
      case _CampoFecha.hasta:
        notifier.filtrarPorFechas(notifier.desde, hasta: elegida);
      case _CampoFecha.dia:
        // Una fecha exacta es un rango de un solo día (el servidor lo toma inclusivo).
        notifier.filtrarPorFechas(elegida, hasta: elegida);
      case null:
        return;
    }
    setState(() => _editandoFecha = null);
  }

  // El botón del calendario abre o cierra la sección. Al abrirla se elige el modo que
  // corresponde al filtro actual: un solo día se muestra como fecha exacta. Al cerrarla
  // se quita el filtro de fechas: la tabla nunca queda filtrada por algo que no se ve.
  void _alternarFiltro() {
    final notifier = ref.read(historialEntregasProvider.notifier);
    if (_filtroAbierto && notifier.hayFechas) notifier.limpiarFechas();
    setState(() {
      _filtroAbierto = !_filtroAbierto;
      _editandoFecha = null;
      if (_filtroAbierto) {
        final unDia =
            notifier.desde != null && notifier.desde == notifier.hasta;
        _modo = unDia ? _ModoFecha.dia : _ModoFecha.periodo;
      }
    });
  }

  // Al pasar a fecha exacta, un periodo de varios días no cabe en un solo campo: se
  // quita para no dejar aplicado un filtro que la pantalla ya no muestra.
  void _cambiarModo(_ModoFecha modo) {
    final notifier = ref.read(historialEntregasProvider.notifier);
    if (modo == _ModoFecha.dia &&
        notifier.hayFechas &&
        notifier.desde != notifier.hasta) {
      notifier.limpiarFechas();
    }
    setState(() {
      _modo = modo;
      _editandoFecha = null;
    });
  }

  // Botón de un campo de fecha: muestra la fecha elegida o, si no hay, su nombre.
  Widget _campoFecha(_CampoFecha campo, String etiqueta, DateTime? valor) =>
      OutlinedButton.icon(
        onPressed: () => setState(() => _editandoFecha = campo),
        icon: const Icon(Icons.calendar_today_outlined, size: 18),
        label: Text(
          valor == null ? etiqueta : _formatoFecha(valor),
          overflow: TextOverflow.ellipsis,
        ),
      );

  @override
  Widget build(BuildContext context) {
    final historial = ref.watch(historialEntregasProvider);
    final notifier = ref.read(historialEntregasProvider.notifier);
    final hoy = DateTime.now();
    final hoyMidnight = DateTime(hoy.year, hoy.month, hoy.day);
    final fechaInicial = _editandoFecha == _CampoFecha.hasta
        ? (notifier.hasta ?? notifier.desde ?? hoyMidnight)
        : (notifier.desde ?? hoyMidnight);

    return Scaffold(
      appBar: const EncabezadoVentanilla(),
      bottomNavigationBar: const BarraNavegacionInferior(
        actual: SeccionApp.ventanilla,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              children: [
                const ImportarEntregas(),
                const SizedBox(height: 16),
                TarjetaSeccion(
                  titulo: 'Historial de entregas',
                  subtitulo: 'Registro de entregas de material y/o equipos.',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // El buscador y, a su lado, el botón del filtro de fechas (AI-93: va
                      // fuera del campo). Los dos tienen la misma altura.
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ValueListenableBuilder(
                                valueListenable: _campo,
                                builder: (context, valor, _) => TextField(
                                  controller: _campo,
                                  inputFormatters: [
                                    _caracteresBusqueda,
                                    LengthLimitingTextInputFormatter(100),
                                  ],
                                  onChanged: _buscar,
                                  textInputAction: TextInputAction.search,
                                  decoration: InputDecoration(
                                    hintText: 'Buscar por solicitante o folio',
                                    prefixIcon: const Icon(Icons.search),
                                    suffixIcon: valor.text.isEmpty
                                        ? null
                                        : IconButton(
                                            tooltip: 'Borrar búsqueda',
                                            onPressed: _limpiar,
                                            icon: const Icon(Icons.close),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _BotonFiltroFechas(
                              activo: notifier.hayFechas,
                              abierto: _filtroAbierto,
                              onPressed: _alternarFiltro,
                            ),
                          ],
                        ),
                      ),
                      // La sección vive en esta tarjeta: el botón del calendario la abre y
                      // la cierra debajo, sin navegar a otra pantalla ni mostrar un diálogo.
                      // Por periodo muestra Desde y Hasta; por fecha exacta, un solo campo.
                      if (_filtroAbierto) ...[
                        const SizedBox(height: 8),
                        // Mismo patrón que "Filtrar por: Más comunes / Todos" de materiales:
                        // etiqueta a la izquierda y las píldoras a la derecha.
                        Row(
                          children: [
                            const Text(
                              'Filtrar por:',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const Spacer(),
                            PildoraFiltro(
                              texto: 'Periodo',
                              seleccionada: _modo == _ModoFecha.periodo,
                              onTap: () => _cambiarModo(_ModoFecha.periodo),
                            ),
                            const SizedBox(width: 8),
                            PildoraFiltro(
                              texto: 'Fecha exacta',
                              seleccionada: _modo == _ModoFecha.dia,
                              onTap: () => _cambiarModo(_ModoFecha.dia),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            if (_modo == _ModoFecha.periodo) ...[
                              Expanded(
                                child: _campoFecha(
                                  _CampoFecha.desde,
                                  'Desde',
                                  notifier.desde,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _campoFecha(
                                  _CampoFecha.hasta,
                                  'Hasta',
                                  notifier.hasta,
                                ),
                              ),
                            ] else
                              Expanded(
                                child: _campoFecha(
                                  _CampoFecha.dia,
                                  'Fecha',
                                  notifier.desde,
                                ),
                              ),
                            if (notifier.hayFechas)
                              IconButton(
                                tooltip: 'Quitar filtro de fecha',
                                onPressed: () {
                                  setState(() => _editandoFecha = null);
                                  notifier.limpiarFechas();
                                },
                                icon: const Icon(Icons.close),
                              ),
                          ],
                        ),
                      ],
                      if (_filtroAbierto && _editandoFecha != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colores.borde),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: CalendarDatePicker(
                            // initialDate solo se lee al montarse: cambiar la key al
                            // pasar de "Desde" a "Hasta" fuerza el nuevo estado.
                            key: ValueKey(_editandoFecha),
                            initialDate: fechaInicial,
                            firstDate: DateTime(2020),
                            lastDate: hoyMidnight,
                            onDateChanged: _elegirFecha,
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () =>
                                setState(() => _editandoFecha = null),
                            child: const Text('Cancelar'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      switch (historial) {
                        AsyncData(:final value) => _Tabla(pagina: value),
                        AsyncError(:final error) => _Error(error: error),
                        _ => const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      },
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    const SizedBox(width: 168, child: _BotonExportar()),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 226,
                      child: FilledButton(
                        // VentanillaEntregaPage reinicia la boleta al abrirse; al terminar
                        // una entrega el historial se recarga solo (entregasTerminadasProvider).
                        onPressed: () => context.push(rutaNuevaEntrega),
                        child: const Text(
                          '+ Nueva entrega',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _ModoFecha { periodo, dia }

enum _CampoFecha { desde, hasta, dia }

/// Botón del filtro de fechas, al lado del buscador (AI-93). Abre y cierra la
/// sección de fechas de la tarjeta; al cerrarla se quita el filtro. Con un filtro
/// aplicado se pinta del color primario para que se note que la tabla está filtrada
/// por fecha.
class _BotonFiltroFechas extends StatelessWidget {
  const _BotonFiltroFechas({
    required this.activo,
    required this.abierto,
    required this.onPressed,
  });

  final bool activo;
  final bool abierto;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Filtrar por fecha',
      child: Semantics(
        // Los lectores de pantalla anuncian si la sección está abierta o cerrada.
        expanded: abierto,
        child: _botonFechas(),
      ),
    );
  }

  Widget _botonFechas() {
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        minimumSize: const Size(48, 48),
        foregroundColor: activo ? Colores.primario : Colores.texto,
        backgroundColor: activo
            ? Colores.primario.withValues(alpha: 0.08)
            : Colors.white,
        side: BorderSide(color: activo ? Colores.primario : Colores.bordeCampo),
      ),
      // Icono relleno mientras la sección está abierta.
      child: Icon(
        abierto ? Icons.calendar_month : Icons.calendar_month_outlined,
      ),
    );
  }
}

/// Aviso al terminar de exportar (AI-79): dónde quedó el archivo y, si se cortó en
/// el tope del servidor, cuántas boletas no alcanzaron a entrar.
String mensajeExportacion(ExportacionHistorial r) {
  final guardado = 'Se guardó ${r.nombre} en ${r.carpeta}.';
  if (!r.recortado) return guardado;
  return '$guardado Trae solo las primeras ${ArchivoHistorial.maximoFilas} de ${r.total} entregas; '
      'usa la búsqueda o las fechas para exportar el resto.';
}

const mensajeErrorExportacion =
    'No se pudo exportar el historial. Intenta de nuevo.';

/// "Exportar Excel" (AI-79): descarga el historial con los filtros activos (búsqueda
/// y fechas) y lo guarda en Descargas. Mientras exporta se desactiva y muestra un
/// indicador; al terminar avisa dónde quedó el archivo o muestra el error.
class _BotonExportar extends ConsumerWidget {
  const _BotonExportar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(exportarHistorialProvider, (anterior, estado) {
      // Solo se avisa cuando termina una exportación (de cargando a listo o error).
      if (anterior?.isLoading != true || estado.isLoading) return;
      final mensaje = switch (estado) {
        AsyncError(:final error) =>
          error is ErrorNegocio ? error.mensaje : mensajeErrorExportacion,
        AsyncData(:final value?) => mensajeExportacion(value),
        _ => null,
      };
      if (mensaje == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(mensaje),
            duration: const Duration(seconds: 6),
          ),
        );
    });
    final exportando = ref.watch(exportarHistorialProvider).isLoading;

    return OutlinedButton.icon(
      onPressed: exportando
          ? null
          : ref.read(exportarHistorialProvider.notifier).exportar,
      icon: exportando
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_outlined, color: Colores.primario),
      label: const Text(
        'Exportar Excel',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Tabla extends ConsumerWidget {
  const _Tabla({required this.pagina});

  final Pagina<EntregaHistorial> pagina;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(historialEntregasProvider.notifier);
    if (pagina.total == 0) {
      final mensaje = notifier.buscando
          ? 'No hay boletas que coincidan con la búsqueda'
          : notifier.hayFechas
          ? 'No hay entregas en el rango de fechas seleccionado.'
          : 'Aún no hay entregas registradas.';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(
            mensaje,
            style: const TextStyle(color: Colores.textoSuave),
          ),
        ),
      );
    }
    return Column(
      children: [
        TablaDatos(
          encabezados: HistorialEntregasPage.encabezados,
          flex: const [1, 1, 1, 1, 1],
          // Al tocar una fila se abre el detalle de esa boleta.
          onTap: (fila) => mostrarDetalleBoleta(context, pagina.items[fila].id),
          filas: [
            for (final e in pagina.items)
              [
                e.folio,
                e.solicitante,
                e.dependencia ?? '—',
                formatearFechaHora(e.entregadoEn),
                e.supervisor ?? '—',
              ],
          ],
        ),
        PaginadorTabla(
          pagina: pagina.pagina,
          totalPaginas: pagina.totalPaginas,
          mostrando: pagina.items.length,
          total: pagina.total,
          onCambiar: notifier.irAPagina,
        ),
      ],
    );
  }
}

class _Error extends ConsumerWidget {
  const _Error({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mensaje = error is ErrorNegocio
        ? (error as ErrorNegocio).mensaje
        : 'No se pudo cargar el historial de entregas.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AvisoCaja(tipo: TipoAviso.error, mensaje: mensaje),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: ref.read(historialEntregasProvider.notifier).recargar,
          child: const Text('Reintentar'),
        ),
      ],
    );
  }
}
