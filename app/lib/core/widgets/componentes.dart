import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../tema/tema.dart';

/// Tarjeta blanca con borde redondeado y título opcional (patrón repetido en el Figma).
class TarjetaSeccion extends StatelessWidget {
  const TarjetaSeccion({super.key, this.titulo, this.subtitulo, required this.child});

  final String? titulo;
  final String? subtitulo;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colores.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titulo != null)
            Text(titulo!,
                style: Theme.of(context)
                    .textTheme
                    .titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700, color: Colores.texto)),
          if (subtitulo != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(subtitulo!, style: const TextStyle(color: Colores.textoSuave)),
            ),
          if (titulo != null || subtitulo != null) const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

enum TipoAviso { advertencia, error, info }

/// Caja de aviso (amarilla = advertencia, roja = error, azul = info).
class AvisoCaja extends StatelessWidget {
  const AvisoCaja({super.key, required this.tipo, this.titulo, required this.mensaje});

  final TipoAviso tipo;
  final String? titulo;
  final String mensaje;

  @override
  Widget build(BuildContext context) {
    final (fondo, texto) = switch (tipo) {
      TipoAviso.advertencia => (Colores.avisoFondo, Colores.avisoTexto),
      TipoAviso.error => (Colores.peligroFondo, Colores.peligro),
      TipoAviso.info => (Colores.infoFondo, Colores.primario),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (titulo != null)
            Text(titulo!, style: TextStyle(color: texto, fontWeight: FontWeight.w700)),
          Text(mensaje, style: TextStyle(color: texto)),
        ],
      ),
    );
  }
}

/// Lista desplegable con etiqueta (usa DropdownButton para no depender de la versión de Flutter).
class CampoSelector<T> extends StatelessWidget {
  const CampoSelector({
    super.key,
    required this.etiqueta,
    required this.valor,
    required this.items,
    required this.onChanged,
    this.hint = 'Selecciona',
  });

  final String etiqueta;
  final T? valor;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(labelText: etiqueta),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          isDense: true,
          value: valor,
          hint: Text(hint),
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class FilaInfo extends StatelessWidget {
  const FilaInfo(this.etiqueta, this.valor, {super.key, this.negrita = false});

  final String etiqueta;
  final String valor;
  final bool negrita;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Colores.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              flex: 2,
              child: Text(etiqueta, style: const TextStyle(color: Colores.textoSuave))),
          Expanded(
              flex: 3,
              child: Text(valor,
                  style: TextStyle(fontWeight: negrita ? FontWeight.w700 : FontWeight.w400))),
        ],
      ),
    );
  }
}

/// Tabla con encabezado y filas alternadas (formato del prototipo).
/// SIEMPRE se ve completa, sin desplazamiento horizontal: las columnas se reparten el ancho
/// disponible y el texto largo baja a otra línea. En pantallas angostas la letra se reduce un poco.
class TablaDatos extends StatelessWidget {
  const TablaDatos({
    super.key,
    required this.encabezados,
    required this.flex,
    required this.filas,
    this.onTap,
    this.resaltada,
    this.primeraNegrita = false,
    this.celda,
  });

  final List<String> encabezados;
  final List<int> flex; // ancho relativo de cada columna
  final List<List<String>> filas;
  final void Function(int fila)? onTap;
  final bool Function(int fila)? resaltada;
  final bool primeraNegrita;
  // Para dibujar un widget (una etiqueta de estado, por ejemplo) en lugar del texto
  // de una celda. Si devuelve null, se dibuja el texto de [filas].
  final Widget? Function(int fila, int columna)? celda;

  Widget _fila(List<String> celdas, bool compacto,
          {Color? color, bool encabezado = false, int? indice}) =>
      Container(
        color: color,
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsets.symmetric(horizontal: compacto ? 8 : 12, vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          for (var k = 0; k < celdas.length; k++)
            Expanded(
              flex: flex[k],
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: (indice == null ? null : celda?.call(indice, k)) ?? Text(celdas[k],
                    softWrap: true,
                    style: TextStyle(
                        fontSize: compacto ? 12.5 : 14,
                        color: Colores.texto,
                        fontWeight: (encabezado || (k == 0 && primeraNegrita))
                            ? FontWeight.w700
                            : FontWeight.w400)),
              ),
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colores.borde),
      ),
      child: LayoutBuilder(builder: (context, caja) {
        final compacto = caja.maxWidth < 600;
        return Column(children: [
          _fila(encabezados, compacto, color: Colores.encabezadoTabla, encabezado: true),
          for (var i = 0; i < filas.length; i++)
            InkWell(
              onTap: onTap == null ? null : () => onTap!(i),
              child: _fila(
                filas[i],
                compacto,
                indice: i,
                color: (resaltada?.call(i) ?? false)
                    ? Colores.infoFondo
                    : (i.isOdd ? Colores.filaAlterna : Colors.white),
              ),
            ),
        ]);
      }),
    );
  }
}

/// Pie de tabla del prototipo: "Mostrando N de M registros" a la izquierda y
/// Anterior · páginas (la actual en un círculo claro) · … · Siguiente a la derecha.
class PaginadorTabla extends StatelessWidget {
  const PaginadorTabla({
    super.key,
    required this.pagina,
    required this.totalPaginas,
    required this.mostrando,
    required this.total,
    required this.onCambiar,
  });

  final int pagina; // empieza en 1
  final int totalPaginas;
  final int mostrando;
  final int total;
  final ValueChanged<int> onCambiar;

  /// null representa los puntos suspensivos.
  static List<int?> paginasVisibles(int actual, int total) {
    if (total <= 5) return [for (var i = 1; i <= total; i++) i];
    final conjunto = <int>{1, total, actual - 1, actual, actual + 1}
      ..removeWhere((p) => p < 1 || p > total);
    final orden = conjunto.toList()..sort();
    final resultado = <int?>[];
    for (var i = 0; i < orden.length; i++) {
      if (i > 0 && orden[i] - orden[i - 1] > 1) resultado.add(null);
      resultado.add(orden[i]);
    }
    return resultado;
  }

  Widget _navegar(String texto, VoidCallback? alPulsar) => TextButton(
        onPressed: alPulsar,
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          foregroundColor: Colores.texto,
          disabledForegroundColor: Colores.deshabilitado,
        ),
        child: Text(texto),
      );

  Widget _numero(int p) {
    final actual = p == pagina;
    return Semantics(
      button: true,
      selected: actual,
      label: 'Página $p',
      child: InkResponse(
        onTap: actual ? null : () => onCambiar(p),
        radius: 24,
        child: SizedBox(
          width: 40,
          height: 48,
          child: Center(
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: actual ? Colores.paginaActual : null, shape: BoxShape.circle),
              child: Text('$p',
                  style: TextStyle(
                      color: Colores.texto,
                      fontWeight: actual ? FontWeight.w700 : FontWeight.w400)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final navegacion = Row(mainAxisSize: MainAxisSize.min, children: [
      _navegar('Anterior', pagina > 1 ? () => onCambiar(pagina - 1) : null),
      for (final p in paginasVisibles(pagina, totalPaginas))
        if (p == null)
          const SizedBox(
              width: 32,
              child: Center(child: Text('…', style: TextStyle(fontWeight: FontWeight.w700))))
        else
          _numero(p),
      _navegar('Siguiente', pagina < totalPaginas ? () => onCambiar(pagina + 1) : null),
    ]);
    final leyenda = Text('Mostrando $mostrando de $total registros',
        style: const TextStyle(color: Colores.texto, fontSize: 13));

    // Prototipo: leyenda a la izquierda y navegación pegada al borde derecho, en la misma fila.
    // La leyenda ocupa el espacio sobrante (Expanded) y la navegación mantiene su ancho natural,
    // así queda a la derecha. En pantallas muy angostas (< 520) se apilan: leyenda arriba y
    // navegación alineada a la derecha debajo.
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(builder: (context, caja) {
        if (caja.maxWidth >= 520) {
          return Row(children: [Expanded(child: leyenda), navegacion]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          leyenda,
          Align(
            alignment: Alignment.centerRight,
            child: FittedBox(fit: BoxFit.scaleDown, child: navegacion),
          ),
        ]);
      }),
    );
  }
}

/// Botón de pestaña del prototipo: seleccionado = azul lleno; no seleccionado = blanco con borde.
class BotonPestana extends StatelessWidget {
  const BotonPestana({super.key, required this.texto, required this.seleccionado, required this.onTap});
  final String texto;
  final bool seleccionado;

  /// null deshabilita la pestaña.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: seleccionado,
      child: Material(
        color: seleccionado ? Colores.primario : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: seleccionado ? Colores.primario : Colores.borde),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Container(
            height: 48,
            alignment: Alignment.center,
            child: Text(texto,
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: seleccionado
                        ? Colors.white
                        : (onTap == null ? Colores.textoSuave : Colores.texto))),
          ),
        ),
      ),
    );
  }
}

/// Píldora de filtro ("Más comunes" / "Todos"): seleccionada = azul claro con borde azul.
class PildoraFiltro extends StatelessWidget {
  const PildoraFiltro({super.key, required this.texto, required this.seleccionada, required this.onTap});
  final String texto;
  final bool seleccionada;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: seleccionada,
      child: Material(
        color: seleccionada ? const Color(0xFFDBEAFE) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: seleccionada ? const Color(0xFF93C5FD) : Colores.borde),
        ),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 18),
            alignment: Alignment.center,
            child: Text(texto,
                style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: seleccionada ? Colores.primario : Colores.texto)),
          ),
        ),
      ),
    );
  }
}

/// Filtro desplegable del prototipo: etiqueta arriba y campo compacto con flecha abajo.
class SelectorCompacto<T> extends StatelessWidget {
  const SelectorCompacto({
    super.key,
    required this.etiqueta,
    required this.valor,
    required this.items,
    required this.onChanged,
    this.hint = 'Todos',
    this.ancho = 170,
  });

  final String etiqueta;
  final T? valor;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final String hint;
  final double ancho;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ancho,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(etiqueta, style: const TextStyle(color: Colores.texto)),
        const SizedBox(height: 8),
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colores.borde),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              isExpanded: true,
              value: valor,
              hint: Text(hint),
              icon: const Icon(Icons.keyboard_arrow_down, size: 18),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ]),
    );
  }
}

/// Un dato con etiqueta pequeña arriba y valor abajo (ej. "Almacén" / "Dormitorios").
/// Si trae [widget] (una etiqueta de estado, un contador...), se dibuja en lugar del texto.
class CampoDato {
  const CampoDato(this.etiqueta, this.valor, {this.widget});
  final String etiqueta;
  final String valor;
  final Widget? widget;
}

/// Rejilla de campos "etiqueta / valor" con columnas del mismo ancho.
/// El número de columnas depende del ancho disponible, así el texto nunca se aprieta:
/// si no caben más columnas, los campos pasan a la siguiente línea.
class RejillaCampos extends StatelessWidget {
  const RejillaCampos({
    super.key,
    required this.campos,
    this.anchoMinimoColumna = 170,
    this.destacarPrimero = true,
  });

  final List<CampoDato> campos;
  final double anchoMinimoColumna;
  final bool destacarPrimero; // el primer valor va en negritas y un poco más grande

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, caja) {
      const separacion = 16.0;
      var columnas = ((caja.maxWidth + separacion) / (anchoMinimoColumna + separacion)).floor();
      columnas = columnas.clamp(1, campos.length);
      final ancho = (caja.maxWidth - separacion * (columnas - 1)) / columnas;
      return Wrap(
        spacing: separacion,
        runSpacing: 12,
        children: [
          for (var i = 0; i < campos.length; i++)
            SizedBox(
              width: ancho,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(campos[i].etiqueta,
                    style: const TextStyle(fontSize: 12, color: Colores.textoSuave)),
                const SizedBox(height: 2),
                campos[i].widget ??
                    Text(campos[i].valor,
                        style: TextStyle(
                            fontSize: (destacarPrimero && i == 0) ? 16 : 14.5,
                            fontWeight:
                                (destacarPrimero && i == 0) ? FontWeight.w700 : FontWeight.w400,
                            color: Colores.texto)),
              ]),
            ),
        ],
      );
    });
  }
}

/// Contenedor con borde redondeado para una lista de fichas separadas por una línea.
class ContenedorLista extends StatelessWidget {
  const ContenedorLista({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colores.borde),
      ),
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const Divider(height: 1, thickness: 1, color: Colores.borde),
          children[i],
        ],
      ]),
    );
  }
}

/// Ficha tocable con campos etiquetados (fila de las listas de selección).
class FilaRegistro extends StatelessWidget {
  const FilaRegistro({
    super.key,
    required this.campos,
    this.indice = 0,
    this.resaltada = false,
    this.onTap,
    this.trailing,
  });

  final List<CampoDato> campos;
  final int indice;
  final bool resaltada;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: resaltada ? Colores.infoFondo : (indice.isOdd ? Colores.filaAlterna : Colors.white),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: RejillaCampos(campos: campos)),
            if (trailing != null) Padding(padding: const EdgeInsets.only(left: 12), child: trailing),
          ]),
        ),
      ),
    );
  }
}

/// Contador "-  1  +" del prototipo (días de préstamo). Botones de 48 px para tableta.
/// Con [onMenos] o [onMas] en null el botón correspondiente se deshabilita.
/// Con [onEscribir] el número se puede escribir a mano (solo dígitos): se llama con lo
/// escrito cada vez que cambia. Un [valor] de 0 se muestra como campo vacío.
class ContadorCompacto extends StatefulWidget {
  const ContadorCompacto({
    super.key,
    required this.valor,
    required this.onMenos,
    required this.onMas,
    this.onEscribir,
    this.etiquetaMenos = 'Disminuir',
    this.etiquetaMas = 'Aumentar',
    this.etiquetaCampo = 'Valor',
    this.sufijo,
  });

  final int valor;
  final VoidCallback? onMenos;
  final VoidCallback? onMas;
  final ValueChanged<String>? onEscribir;
  final String etiquetaMenos;
  final String etiquetaMas;
  final String etiquetaCampo; // lectura de pantalla del campo editable
  final String? sufijo; // ej. "días"

  @override
  State<ContadorCompacto> createState() => _ContadorCompactoState();
}

class _ContadorCompactoState extends State<ContadorCompacto> {
  late final TextEditingController _campo = TextEditingController(text: _texto(widget.valor));

  static String _texto(int valor) => valor == 0 ? '' : '$valor';

  @override
  void didUpdateWidget(ContadorCompacto anterior) {
    super.didUpdateWidget(anterior);
    // Los botones (o el límite máximo) cambian el valor desde afuera: se refleja en el
    // campo. Si lo escrito ya vale lo mismo (por ejemplo "0" o vacío) no se toca,
    // para no borrarle lo que la persona tecleó.
    if (widget.onEscribir != null && (int.tryParse(_campo.text) ?? 0) != widget.valor) {
      _campo.text = _texto(widget.valor);
    }
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const estiloNumero = TextStyle(fontSize: 15, color: Colores.texto);
    // Wrap: si el campo es angosto, el sufijo baja a otra línea en vez de desbordarse.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colores.borde),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
                tooltip: widget.etiquetaMenos,
                onPressed: widget.onMenos,
                icon: const Icon(Icons.remove, size: 18)),
            if (widget.onEscribir == null)
              SizedBox(
                  width: 28,
                  child: Text('${widget.valor}', textAlign: TextAlign.center, style: estiloNumero))
            else
              SizedBox(
                width: 56,
                child: Semantics(
                  label: widget.etiquetaCampo,
                  child: TextField(
                    controller: _campo,
                    onChanged: widget.onEscribir,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: estiloNumero,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    // Sin el recuadro del tema: el recuadro es el del contador.
                    decoration: const InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.symmetric(vertical: 14),
                    ),
                  ),
                ),
              ),
            IconButton(
                tooltip: widget.etiquetaMas,
                onPressed: widget.onMas,
                icon: const Icon(Icons.add, size: 18)),
          ]),
        ),
        if (widget.sufijo != null)
          Text(widget.sufijo!, style: const TextStyle(color: Colores.textoSuave)),
      ],
    );
  }
}
