import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errores/error_negocio.dart';
import '../../../../core/tema/tema.dart';
import '../../../../core/widgets/componentes.dart';
import '../../../ventanilla/datos/boletas_repositorio.dart'
    show formatearHoraFecha;
import '../../datos/prestamo.dart';
import '../panel_prestamos_controlador.dart';
import 'etiqueta_seguimiento.dart';
import 'prestamo_detalle_modal.dart';

/// Pestaña "Préstamos activos" (Figma): buscador, tabla de préstamos activos con
/// "Activo · Quedan X días" y "Equipo no devuelto" con los próximos a vencer y los
/// vencidos. La búsqueda (código, equipo o solicitante) aplica a las dos secciones.
class PanelPrestamosActivos extends ConsumerStatefulWidget {
  const PanelPrestamosActivos({super.key});

  /// "Préstamo" es el folio del préstamo y "Activo", el código del equipo.
  static const encabezados = [
    'Préstamo',
    'Activo',
    'Equipo',
    'Solicitante',
    'Fecha y hora préstamo',
    'Estado',
  ];

  static const hintBusqueda = 'Buscar por activo, equipo o solicitante';

  /// Espera desde la última tecla antes de consultar, igual que los demás buscadores.
  static const esperaBusqueda = Duration(milliseconds: 300);

  @override
  ConsumerState<PanelPrestamosActivos> createState() =>
      _PanelPrestamosActivosState();
}

// Solo los caracteres que acepta el servidor en `q` (letras, números, espacios y
// . - / # '): así nunca se manda una búsqueda que respondería 400. Tampoco deja pasar emojis.
final _caracteresBusqueda = FilteringTextInputFormatter.allow(
  RegExp(r"[\p{L}\p{N} .\-/#']", unicode: true),
);

class _PanelPrestamosActivosState extends ConsumerState<PanelPrestamosActivos> {
  Timer? _espera;
  final _campo = TextEditingController();

  @override
  void dispose() {
    _espera?.cancel();
    _campo.dispose();
    super.dispose();
  }

  void _buscar(String texto) {
    _espera?.cancel();
    _espera = Timer(
      PanelPrestamosActivos.esperaBusqueda,
      () => ref.read(consultaPrestamosActivosProvider.notifier).set(texto),
    );
  }

  // La "x" del campo regresa a todos los préstamos activos sin esperar.
  void _limpiar() {
    _espera?.cancel();
    _campo.clear();
    ref.read(consultaPrestamosActivosProvider.notifier).set('');
  }

  @override
  Widget build(BuildContext context) {
    final panel = ref.watch(panelPrestamosProvider);
    final noDevuelto = ref.watch(equipoNoDevueltoProvider);
    final buscando = buscandoPrestamosActivos(
      ref.watch(consultaPrestamosActivosProvider),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TarjetaSeccion(
          titulo: 'Buscar préstamo activo',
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
                hintText: PanelPrestamosActivos.hintBusqueda,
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
        const SizedBox(height: 16),
        TarjetaSeccion(
          // Sin buscar, los por vencer y vencidos van en "Equipo no devuelto"; al buscar
          // la tabla muestra todos los activos (ver PanelPrestamosControlador).
          titulo: buscando ? 'Préstamos activos' : 'Préstamos vigentes',
          child: switch (panel) {
            AsyncData(:final value) => _Tabla(
              pagina: value,
              buscando: buscando,
            ),
            AsyncError(:final error) => _Error(
              error: error,
              mensajeGeneral: 'No se pudieron cargar los préstamos activos.',
              onReintentar: ref.read(panelPrestamosProvider.notifier).recargar,
            ),
            _ => const _Cargando(),
          },
        ),
        const SizedBox(height: 16),
        TarjetaSeccion(
          titulo: 'Equipo no devuelto',
          child: switch (noDevuelto) {
            AsyncData(:final value) => _EquipoNoDevuelto(
              equipo: value,
              buscando: buscando,
            ),
            AsyncError(:final error) => _Error(
              error: error,
              mensajeGeneral: 'No se pudo cargar el equipo no devuelto.',
              onReintentar: () => ref.invalidate(equipoNoDevueltoProvider),
            ),
            _ => const _Cargando(),
          },
        ),
      ],
    );
  }
}

class _Cargando extends StatelessWidget {
  const _Cargando();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 48),
    child: Center(child: CircularProgressIndicator()),
  );
}

class _Vacio extends StatelessWidget {
  const _Vacio(this.mensaje);

  final String mensaje;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Center(
      child: Text(
        mensaje,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colores.textoSuave),
      ),
    ),
  );
}

class _Tabla extends ConsumerWidget {
  const _Tabla({required this.pagina, required this.buscando});

  final PaginaPrestamos pagina;
  final bool buscando;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (pagina.total == 0) {
      return _Vacio(
        buscando
            ? 'No hay préstamos activos que coincidan con la búsqueda.'
            : 'No hay préstamos vigentes.',
      );
    }
    return Column(
      children: [
        // HU10: tocar un préstamo abre el modal de detalle.
        TablaDatos(
          encabezados: PanelPrestamosActivos.encabezados,
          flex: const [3, 2, 3, 3, 3, 4],
          onTap: (fila) =>
              showPrestamoDetalleModalPorId(context, id: pagina.items[fila].id),
          celda: (fila, columna) => columna == 5
              ? EtiquetaSeguimiento(prestamo: pagina.items[fila])
              : null,
          filas: [
            for (final p in pagina.items)
              [
                p.folio,
                p.codigo,
                p.herramienta,
                p.custodio,
                p.prestadoEn == null ? '—' : formatearHoraFecha(p.prestadoEn),
                textoSeguimiento(p),
              ],
          ],
        ),
        // El Figma no muestra paginador porque caben todos; aparece solo si hay más
        // préstamos activos de los que caben en una página.
        if (pagina.totalPaginas > 1)
          PaginadorTabla(
            pagina: pagina.pagina,
            totalPaginas: pagina.totalPaginas,
            mostrando: pagina.items.length,
            total: pagina.total,
            onCambiar: ref.read(panelPrestamosProvider.notifier).irAPagina,
          ),
      ],
    );
  }
}

/// Tarjetas de "Equipo no devuelto", de dos en dos como en el Figma.
class _EquipoNoDevuelto extends StatelessWidget {
  const _EquipoNoDevuelto({required this.equipo, required this.buscando});

  final EquipoNoDevuelto equipo;
  final bool buscando;

  @override
  Widget build(BuildContext context) {
    if (equipo.total == 0) {
      return _Vacio(
        buscando
            ? 'Ningún equipo no devuelto coincide con la búsqueda.'
            : 'No hay equipo pendiente de devolución.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, caja) {
            const separacion = 16.0;
            // En un teléfono angosto va una por fila.
            final columnas = caja.maxWidth >= 480 ? 2 : 1;
            final ancho =
                (caja.maxWidth - separacion * (columnas - 1)) / columnas;
            return Wrap(
              spacing: separacion,
              runSpacing: separacion,
              children: [
                for (final p in equipo.prestamos)
                  SizedBox(
                    width: ancho,
                    child: TarjetaNoDevuelto(prestamo: p),
                  ),
              ],
            );
          },
        ),
        if (equipo.prestamos.length < equipo.total)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Mostrando ${equipo.prestamos.length} de ${equipo.total}. '
              'Usa la búsqueda para encontrar el resto.',
              style: const TextStyle(color: Colores.textoSuave, fontSize: 13),
            ),
          ),
      ],
    );
  }
}

/// Tarjeta de un préstamo próximo a vencer (amarilla) o vencido (roja), como en el
/// Figma: "activo · equipo", folio, solicitante, fecha prevista y "Se entrega hoy"/
/// "Retraso de X días". Al tocarla se abre el detalle del préstamo.
class TarjetaNoDevuelto extends StatelessWidget {
  const TarjetaNoDevuelto({super.key, required this.prestamo});

  final PrestamoResumen prestamo;

  @override
  Widget build(BuildContext context) {
    final vencido = prestamo.seguimiento == SeguimientoPrestamo.vencido;
    final fondo = vencido ? Colores.peligroFondo : Colores.avisoFondo;
    final acento = vencido ? Colores.peligro : Colores.avisoTexto;
    // El color va en el Material (no en un Container) para que se vea el efecto
    // del InkWell al tocar la tarjeta.
    return Material(
      color: fondo,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => showPrestamoDetalleModalPorId(context, id: prestamo.id),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${prestamo.codigo} · ${prestamo.herramienta}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: Colores.texto,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Préstamo ${prestamo.folio}',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Colores.textoSuave,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                prestamo.custodio,
                style: const TextStyle(color: Colores.texto),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      prestamo.fechaPrevista == null
                          ? '—'
                          : formatearHoraFecha(prestamo.fechaPrevista),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Colores.textoSuave,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    textoPendiente(prestamo),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: acento,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error({
    required this.error,
    required this.mensajeGeneral,
    required this.onReintentar,
  });

  final Object error;
  final String mensajeGeneral;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final mensaje = error is ErrorNegocio
        ? (error as ErrorNegocio).mensaje
        : mensajeGeneral;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AvisoCaja(tipo: TipoAviso.error, mensaje: mensaje),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: onReintentar,
          child: const Text('Reintentar'),
        ),
      ],
    );
  }
}
