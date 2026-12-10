import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errores/error_negocio.dart';
import '../../../../core/validacion/sin_emojis.dart';
import '../../../../core/tema/tema.dart';
import '../../../../core/widgets/componentes.dart';
import '../../datos/ventanilla_repositorio_api.dart' show minimoCaracteresBusqueda;
import '../dialogos/dialogo_agregar_material.dart';
import '../dialogos/dialogo_lista_materiales.dart';
import '../entrega_controlador.dart';
import 'seleccion_activos.dart';

/// Paso 2: "Selecciona material o equipo a entregar".
/// Materiales: búsqueda + "Más comunes"/"Todos" + filtros de categoría, tipo y almacén.
/// Activos (HU8): la búsqueda filtra la tabla "Resultados"; arriba va "Seleccionados"
/// (ver seleccion_activos.dart).
class PasoMateriales extends ConsumerStatefulWidget {
  const PasoMateriales({super.key});

  @override
  ConsumerState<PasoMateriales> createState() => _PasoMaterialesState();
}

class _PasoMaterialesState extends ConsumerState<PasoMateriales> {
  int _pestana = 0;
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
    // La pestaña se toma al escribir, no a los 300 ms: si se cambia de pestaña
    // mientras tanto, la búsqueda se guarda donde se escribió.
    final pestana = _pestana;
    _espera = Timer(const Duration(milliseconds: 300), () {
      if (pestana == 0) {
        ref.read(filtroMaterialesProvider.notifier).setConsulta(texto);
      } else {
        ref.read(consultaActivosProvider.notifier).set(texto);
      }
    });
  }

  // Cada pestaña recuerda su propia búsqueda: el campo muestra la de la pestaña elegida.
  void _cambiarPestana(int pestana) {
    if (pestana == _pestana) return;
    setState(() => _pestana = pestana);
    _campo.text =
        pestana == 0 ? ref.read(filtroMaterialesProvider).consulta : ref.read(consultaActivosProvider);
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(entregaControllerProvider);

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: () => mostrarDialogoListaMateriales(context),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 56),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: Badge(
              isLabelVisible: e.totalPartidas > 0,
              label: Text('${e.totalPartidas}'),
              child: const Icon(Icons.assignment_turned_in_outlined, size: 28),
            ),
            label: const Text('Materiales a entregar', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
        ),
        const SizedBox(height: 12),
        TarjetaSeccion(
          titulo: 'Selecciona material o equipo a entregar',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: BotonPestana(
                      texto: 'Materiales',
                      seleccionado: _pestana == 0,
                      onTap: () => _cambiarPestana(0))),
              const SizedBox(width: 12),
              Expanded(
                  child: BotonPestana(
                      texto: 'Activos',
                      seleccionado: _pestana == 1,
                      // Las herramientas solo se prestan a personal registrado.
                      onTap: e.sinRegistro ? null : () => _cambiarPestana(1))),
            ]),
            const SizedBox(height: 12),
            if (e.sinRegistro) ...[
              const AvisoCaja(tipo: TipoAviso.info, mensaje: mensajeHerramientasSinRegistro),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _campo,
              inputFormatters: formattersSinEmojis,
              onChanged: _buscar,
              decoration: InputDecoration(
                hintText: _pestana == 0
                    ? 'Buscar por código o concepto/alias del material'
                    : 'Buscar por código, nombre o número de serie del equipo',
                suffixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            if (_pestana == 0) const _FiltrosMateriales(),
            if (_pestana == 0) const _ResultadosMateriales() else const SeleccionActivos(),
          ]),
        ),
      ],
    );
  }
}

class _FiltrosMateriales extends ConsumerWidget {
  const _FiltrosMateriales();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filtro = ref.watch(filtroMaterialesProvider);
    final notif = ref.read(filtroMaterialesProvider.notifier);
    final opciones = ref.watch(opcionesFiltrosProvider);

    Widget selector(String etiqueta, String? valor, List<String> lista, ValueChanged<String?> alCambiar) =>
        SelectorCompacto<String?>(
          etiqueta: etiqueta,
          valor: valor,
          items: [
            const DropdownMenuItem<String?>(value: null, child: Text('Todos')),
            for (final o in lista) DropdownMenuItem<String?>(value: o, child: Text(o)),
          ],
          onChanged: alCambiar,
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Text('Filtrar por:', style: TextStyle(fontWeight: FontWeight.w700)),
        const Spacer(),
        PildoraFiltro(
            texto: 'Más comunes',
            seleccionada: filtro.soloComunes,
            onTap: () => notif.setSoloComunes(true)),
        const SizedBox(width: 8),
        PildoraFiltro(
            texto: 'Todos',
            seleccionada: !filtro.soloComunes,
            onTap: () => notif.setSoloComunes(false)),
      ]),
      const SizedBox(height: 16),
      opciones.when(
        loading: () => const LinearProgressIndicator(),
        error: (_, _) => const AvisoCaja(
            tipo: TipoAviso.error, mensaje: 'No se pudieron cargar los filtros.'),
        data: (o) => Wrap(spacing: 12, runSpacing: 12, children: [
          selector('Categoría', filtro.categoria, o.categorias, notif.setCategoria),
          selector('Tipo', filtro.tipo, o.tipos, notif.setTipo),
          selector('Almacén', filtro.almacen, o.almacenes, notif.setAlmacen),
        ]),
      ),
      const SizedBox(height: 16),
      const Text('Resultados', style: TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
    ]);
  }
}

/// Por qué la pestaña Activos está deshabilitada (HU8).
const mensajeHerramientasSinRegistro =
    'Las herramientas solo se prestan a personal registrado. Para prestar una, '
    'regresa y elige al solicitante de la lista.';

// Mensajes de la búsqueda de materiales (AI-30 y AI-62).
const mensajeEscribeParaBuscar = 'Escribe al menos 2 caracteres para buscar';
const mensajeSinMateriales = 'No hay materiales disponibles con ese nombre';
const mensajeSinMaterialesComunes =
    'No hay materiales disponibles con ese nombre. Prueba con el filtro Todos.';
const mensajeSinMasComunes =
    'No hay materiales disponibles en "Más comunes". Prueba con el filtro Todos.';
const mensajeSinMaterialesFiltros = 'No hay materiales disponibles con esos filtros';
const mensajeErrorCatalogo = 'No se pudo cargar el catálogo.';

// Qué decir cuando la lista llega vacía, según lo que el usuario escribió y eligió.
String mensajeListaVacia(FiltroMateriales filtro) {
  final texto = filtro.consulta.trim();
  // Con 1 carácter la API no se consulta (pide 2 o más).
  if (texto.isNotEmpty && texto.length < minimoCaracteresBusqueda) {
    return mensajeEscribeParaBuscar;
  }
  // Con "Más comunes" seleccionado, el texto busca solo dentro de ellos (opción A):
  // se sugiere "Todos" para buscar en todos los materiales.
  if (texto.isNotEmpty) {
    return filtro.soloComunes ? mensajeSinMaterialesComunes : mensajeSinMateriales;
  }
  return filtro.soloComunes ? mensajeSinMasComunes : mensajeSinMaterialesFiltros;
}

class _ResultadosMateriales extends ConsumerWidget {
  const _ResultadosMateriales();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(entregaControllerProvider);
    final filtro = ref.watch(filtroMaterialesProvider);
    return ref.watch(materialesProvider).when(
          loading: () => const Padding(
              padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          // Si el servidor mandó un mensaje (por ejemplo, la sesión expiró), se muestra ese.
          error: (error, _) => AvisoCaja(
              tipo: TipoAviso.error,
              mensaje: error is ErrorNegocio ? error.mensaje : mensajeErrorCatalogo),
          data: (pagina) => pagina.items.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(mensajeListaVacia(filtro),
                      style: const TextStyle(color: Colores.textoSuave)))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ContenedorLista(children: [
                    for (var i = 0; i < pagina.items.length; i++)
                      Builder(builder: (context) {
                        final m = pagina.items[i];
                        final agregado = e.materiales.any((x) => x.material.codigo == m.codigo);
                        return FilaRegistro(
                          indice: i,
                          resaltada: agregado,
                          campos: [
                            CampoDato('Alias', m.alias),
                            CampoDato('Concepto', m.concepto),
                            CampoDato('Código', m.codigo),
                            CampoDato('Categoría', m.categoria),
                            CampoDato('Almacén', m.almacen),
                            CampoDato('Existencia', m.existenciaTexto),
                          ],
                          trailing: Icon(
                              agregado ? Icons.check_circle : Icons.add_circle_outline,
                              color: agregado ? Colores.exitoOscuro : Colores.primario),
                          onTap: () => mostrarDialogoAgregarMaterial(context, m),
                        );
                      }),
                  ]),
                  PaginadorTabla(
                    pagina: pagina.pagina,
                    totalPaginas: pagina.totalPaginas,
                    mostrando: pagina.items.length,
                    total: pagina.total,
                    onCambiar: ref.read(paginaMaterialesProvider.notifier).set,
                  ),
                ]),
        );
  }
}
