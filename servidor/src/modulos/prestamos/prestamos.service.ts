import { Injectable } from '@nestjs/common';
import { LIMITE_LISTA_POR_DEFECTO } from '../../comun/dto/paginacion.dto';
import { ErrorNegocio, parsearErrorBase } from '../../comun/errores/error-negocio';
import { fechaHoraHermosillo, generarXlsx } from '../../comun/excel/libro-excel';
import { SupabaseService } from '../../supabase/supabase.service';
import { ExportarPrestamosDto } from './dto/exportar-prestamos.dto';
import { HistorialPrestamosDto } from './dto/historial-prestamos.dto';
import { PanelPrestamosDto, SEGUIMIENTOS_PANEL, SeguimientoPanel } from './dto/panel-prestamos.dto';
import { PrestamosActivosDto } from './dto/prestamos-activos.dto';

// Préstamo activo tal como lo muestra el panel (HU10 E1-E3). diasRestantes solo
// viene en VIGENTE y PROXIMO_A_VENCER; diasRetraso solo en VENCIDO.
export interface PrestamoPanel {
  id: number;
  folio: string;
  trabajadorId: number | null;
  custodio: string;
  herramienta: string;
  codigo: string;
  modelo: string;
  numeroSerie: string;
  prestadoEn: string;
  fechaPrevista: string;
  seguimiento: string;
  diasRestantes: number | null;
  diasRetraso: number | null;
}

export interface PanelPrestamos {
  datos: PrestamoPanel[];
  total: number;
  pagina: number;
  porPagina: number;
  conteos: Record<SeguimientoPanel, number>;
}

export interface PrestamosActivos {
  datos: PrestamoPanel[];
  total: number;
  pagina: number;
  porPagina: number;
}

export type CumplimientoPrestamo =
  'VIGENTE' | 'PROXIMO_A_VENCER' | 'VENCIDO' | 'A_TIEMPO' | 'CON_RETRASO' | 'ROBO_EXTRAVIO';

// El historial conserva la forma plana del panel y agrega la devolución y el
// cumplimiento. Así la app puede reutilizar el mismo modelo de la lista.
export interface PrestamoHistorial extends PrestamoPanel {
  devueltoEn: string | null;
  condicion: string | null;
  cumplimiento: CumplimientoPrestamo;
}

export interface HistorialPrestamos {
  datos: PrestamoHistorial[];
  total: number;
  pagina: number;
  porPagina: number;
}

export interface DevolucionPrestamo {
  folio: string;
  devueltoEn: string;
  condicion: string;
  descripcionDano: string | null;
  observaciones: string | null;
  diasRetraso: number;
}

export interface ReporteRoboPrestamo {
  folio: string;
  declaracion: string;
  reportadoEn: string;
  // AI-103: datos del incidente; null en reportes anteriores.
  tipo: string | null;
  fechaIncidente: string | null;
  horaIncidente: string | null;
  lugar: string | null;
}

export interface DetallePrestamo {
  id: number;
  folio: string;
  boletaFolio: string | null;
  numeroSolicitud: string | null;
  campusId: number;
  estado: string;
  seguimiento: string;
  cumplimiento: CumplimientoPrestamo;
  diasRestantes: number | null;
  diasRetraso: number | null;
  activo: {
    id: number;
    codigo: string;
    nombre: string;
    modelo: string;
    numeroSerie: string;
  };
  solicitante: {
    trabajadorId: number | null;
    nombre: string;
  };
  prestadoEn: string;
  fechaPrevista: string;
  devueltoEn: string | null;
  diasPrestamo: number;
  devolucion: DevolucionPrestamo | null;
  reporteRobo: ReporteRoboPrestamo | null;
}

type Cliente = ReturnType<SupabaseService['clienteDeUsuario']>;

const CAMPOS_DETALLE =
  'prestamo_id, folio, boleta_folio, activo_id, codigo, herramienta, modelo, numero_serie, ' +
  'trabajador_id, custodio, numero_solicitud, campus_id, dias_prestamo, prestado_en, ' +
  'fecha_prevista, estado, seguimiento, dias_restantes, dias_retraso, devuelto_en, condicion';
const CAMPOS_DEVOLUCION =
  'folio, devuelto_en, condicion, descripcion_dano, observaciones, dias_retraso';
const CAMPOS_REPORTE =
  'folio, declaracion, reportado_en, tipo, fecha_incidente, hora_incidente, lugar';

// La vista y las tablas generan columnas anulables; en un préstamo real estos
// campos siempre vienen, así que se normalizan al leerlos.
interface FilaDetallePrestamo {
  prestamo_id: number;
  folio: string;
  boleta_folio: string | null;
  activo_id: number;
  codigo: string;
  herramienta: string;
  modelo: string;
  numero_serie: string;
  trabajador_id: number | null;
  custodio: string;
  numero_solicitud: string | null;
  campus_id: number;
  dias_prestamo: number;
  prestado_en: string;
  fecha_prevista: string;
  estado: string;
  seguimiento: string;
  dias_restantes: number | null;
  dias_retraso: number | null;
  devuelto_en: string | null;
  condicion: string | null;
}

// AI-112: exportación a Excel. Mismo tope que el Excel de boletas y que el máximo
// de filas que devuelve buscar_prestamos.
export const LIMITE_EXPORTACION_PRESTAMOS = 1000;
export const CABECERAS_EXPORTACION_PRESTAMOS = [
  'código',
  'equipo',
  'modelo',
  'serie',
  'solicitante',
  'fecha de préstamo',
  'fecha prevista',
  'fecha de devolución',
  'estado',
  'días de retraso',
] as const;
const ETIQUETAS_SEGUIMIENTO: Record<string, string> = {
  VIGENTE: 'Vigente',
  PROXIMO_A_VENCER: 'Próximo a vencer',
  VENCIDO: 'Vencido',
  DEVUELTO: 'Devuelto',
  ROBO_EXTRAVIO: 'Robo o extravío',
};

// Préstamos de herramientas y equipos (HU10). La búsqueda, el orden (más reciente
// primero) y el límite al campus del usuario los resuelve buscar_prestamos (AI-107),
// que filtra por mis_campus(); aquí se usa siempre el token del usuario.
@Injectable()
export class PrestamosService {
  constructor(private readonly supabase: SupabaseService) {}

  // AI-110: página de préstamos activos con los conteos por seguimiento para los
  // indicadores. Los conteos respetan el custodio pero no el estado elegido, así
  // el panel sigue mostrando cuántos hay de cada uno al filtrar.
  async panel(token: string, dto: PanelPrestamosDto): Promise<PanelPrestamos> {
    const pagina = dto.pagina ?? 1;
    const porPagina = dto.porPagina ?? LIMITE_LISTA_POR_DEFECTO;
    const cliente = this.supabase.clienteDeUsuario(token);
    const seguimientos: SeguimientoPanel[] = dto.estado ? [dto.estado] : [...SEGUIMIENTOS_PANEL];

    // El texto de búsqueda (q) se aplica a la página y a los conteos.
    const [filas, ...totales] = await Promise.all([
      this.buscar(
        cliente,
        seguimientos,
        dto.trabajadorId,
        porPagina,
        (pagina - 1) * porPagina,
        dto.q,
      ),
      // Una fila basta: cada fila trae el total de su seguimiento.
      ...SEGUIMIENTOS_PANEL.map((s) => this.buscar(cliente, [s], dto.trabajadorId, 1, 0, dto.q)),
    ]);

    const conteos = Object.fromEntries(
      SEGUIMIENTOS_PANEL.map((s, i) => [s, totalDe(totales[i])]),
    ) as Record<SeguimientoPanel, number>;

    return {
      datos: filas.map(aPrestamoPanel),
      // Del conteo y no de la página: una página fuera de rango no trae filas,
      // pero el total sigue siendo el de los préstamos que cumplen el filtro.
      total: seguimientos.reduce((suma, s) => suma + conteos[s], 0),
      pagina,
      porPagina,
      conteos,
    };
  }

  // HU9: búsqueda de préstamos activos para elegir cuál se devuelve o se reporta.
  // Pide solo los seguimientos del panel (VIGENTE, PROXIMO_A_VENCER y VENCIDO), que
  // la RPC traduce a estado ACTIVO; buscar_prestamos limita a los campus del usuario
  // y busca el texto en el código del activo, la herramienta y el solicitante.
  async activos(token: string, dto: PrestamosActivosDto): Promise<PrestamosActivos> {
    const pagina = dto.pagina ?? 1;
    const porPagina = dto.porPagina ?? LIMITE_LISTA_POR_DEFECTO;
    const cliente = this.supabase.clienteDeUsuario(token);
    const filas = await this.buscar(
      cliente,
      [...SEGUIMIENTOS_PANEL],
      undefined,
      porPagina,
      (pagina - 1) * porPagina,
      dto.q,
    );

    // Igual que el historial: una página fuera de rango no trae filas ni total.
    let total = totalDe(filas);
    if (filas.length === 0 && pagina > 1) {
      total = totalDe(await this.buscar(cliente, [...SEGUIMIENTOS_PANEL], undefined, 1, 0, dto.q));
    }

    return {
      datos: filas.map(aPrestamoPanel),
      total,
      pagina,
      porPagina,
    };
  }

  // Historial de préstamos: activos, devueltos y robo/extravío. Reutiliza la misma
  // RPC del panel sin enviar seguimientos ni custodio, para que la RPC aplique sus
  // valores por omisión y busque en todos los estados.
  async historial(token: string, dto: HistorialPrestamosDto): Promise<HistorialPrestamos> {
    const pagina = dto.pagina ?? 1;
    const porPagina = dto.porPagina ?? LIMITE_LISTA_POR_DEFECTO;
    const cliente = this.supabase.clienteDeUsuario(token);
    const filas = await this.buscar(
      cliente,
      undefined,
      undefined,
      porPagina,
      (pagina - 1) * porPagina,
      dto.q,
    );

    // Cada fila trae el total, pero una página fuera de rango no trae filas.
    // En ese caso se pide una sola fila al inicio para recuperar el total real.
    let total = totalDe(filas);
    if (filas.length === 0 && pagina > 1) {
      total = totalDe(await this.buscar(cliente, undefined, undefined, 1, 0, dto.q));
    }

    return {
      datos: filas.map(aPrestamoHistorial),
      total,
      pagina,
      porPagina,
    };
  }

  // AI-112: los préstamos de la pantalla y filtros indicados en un .xlsx, sin
  // paginar y hasta el tope. El panel solo exporta activos; el historial, todos
  // los estados (buscar_prestamos los incluye cuando no se envían seguimientos).
  async exportar(
    token: string,
    dto: ExportarPrestamosDto,
  ): Promise<{ archivo: Buffer; total: number }> {
    const seguimientos: SeguimientoPanel[] | undefined = dto.estado
      ? [dto.estado]
      : dto.vista === 'panel'
        ? [...SEGUIMIENTOS_PANEL]
        : undefined;
    const filas = await this.buscar(
      this.supabase.clienteDeUsuario(token),
      seguimientos,
      dto.trabajadorId,
      LIMITE_EXPORTACION_PRESTAMOS,
      0,
      dto.q,
    );

    const archivo = await generarXlsx({
      nombre: 'Préstamos',
      cabeceras: CABECERAS_EXPORTACION_PRESTAMOS,
      anchos: [14, 28, 16, 18, 28, 18, 18, 20, 18, 16],
      filas: filas.map((fila) => [
        fila.codigo,
        fila.herramienta,
        fila.modelo,
        fila.numero_serie,
        fila.custodio,
        fechaHoraHermosillo(fila.prestado_en),
        fechaHoraHermosillo(fila.fecha_prevista),
        fechaHoraHermosillo(fila.devuelto_en),
        ETIQUETAS_SEGUIMIENTO[fila.seguimiento] ?? fila.seguimiento,
        fila.dias_retraso ?? '',
      ]),
    });

    // Viene de count(*) over () en la RPC: puede ser mayor que las filas del archivo.
    return { archivo, total: totalDe(filas) };
  }

  // Detalle de un préstamo (HU10): la vista aplica la RLS por campus, así que un
  // préstamo de otro campus se comporta como inexistente. La devolución y el
  // reporte de robo se consultan solo cuando el estado los requiere.
  async obtener(token: string, prestamoId: number): Promise<DetallePrestamo> {
    const cliente = this.supabase.clienteDeUsuario(token);
    const { data, error } = await cliente
      .from('vista_seguimiento_prestamos')
      .select(CAMPOS_DETALLE)
      .eq('prestamo_id', prestamoId)
      .maybeSingle();
    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);
    if (!data) {
      throw new ErrorNegocio('PRESTAMO_NO_EXISTE', `El préstamo ${prestamoId} no existe.`);
    }

    const fila = data as unknown as FilaDetallePrestamo;
    const [devolucion, reporteRobo] = await Promise.all([
      fila.estado === 'DEVUELTO' ? this.devolucionDe(cliente, prestamoId) : Promise.resolve(null),
      fila.estado === 'ROBO_EXTRAVIO' ? this.reporteDe(cliente, prestamoId) : Promise.resolve(null),
    ]);

    return {
      id: Number(fila.prestamo_id),
      folio: fila.folio,
      boletaFolio: fila.boleta_folio,
      numeroSolicitud: fila.numero_solicitud,
      campusId: Number(fila.campus_id),
      estado: fila.estado,
      seguimiento: fila.seguimiento,
      cumplimiento: cumplimientoDe(fila),
      diasRestantes: fila.dias_restantes,
      diasRetraso: fila.dias_retraso,
      activo: {
        id: Number(fila.activo_id),
        codigo: fila.codigo,
        nombre: fila.herramienta,
        modelo: fila.modelo,
        numeroSerie: fila.numero_serie,
      },
      solicitante: {
        trabajadorId: fila.trabajador_id == null ? null : Number(fila.trabajador_id),
        nombre: fila.custodio,
      },
      prestadoEn: fila.prestado_en,
      fechaPrevista: fila.fecha_prevista,
      devueltoEn: fila.devuelto_en,
      diasPrestamo: Number(fila.dias_prestamo),
      devolucion,
      reporteRobo,
    };
  }

  private async devolucionDe(
    cliente: Cliente,
    prestamoId: number,
  ): Promise<DevolucionPrestamo | null> {
    const { data, error } = await cliente
      .from('devoluciones')
      .select(CAMPOS_DEVOLUCION)
      .eq('prestamo_id', prestamoId)
      .maybeSingle();
    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);
    if (!data) return null;

    return {
      folio: data.folio,
      devueltoEn: data.devuelto_en,
      condicion: data.condicion,
      descripcionDano: data.descripcion_dano,
      observaciones: data.observaciones,
      diasRetraso: Number(data.dias_retraso),
    };
  }

  private async reporteDe(
    cliente: Cliente,
    prestamoId: number,
  ): Promise<ReporteRoboPrestamo | null> {
    const { data, error } = await cliente
      .from('reportes_robo_extravio')
      .select(CAMPOS_REPORTE)
      .eq('prestamo_id', prestamoId)
      .maybeSingle();
    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);
    if (!data) return null;

    return {
      folio: data.folio,
      declaracion: data.declaracion,
      reportadoEn: data.reportado_en,
      tipo: data.tipo ?? null,
      fechaIncidente: data.fecha_incidente ?? null,
      // PostgREST manda la hora como HH:MM:SS; se deja HH:MM.
      horaIncidente: data.hora_incidente ? data.hora_incidente.slice(0, 5) : null,
      lugar: data.lugar ?? null,
    };
  }

  private async buscar(
    cliente: Cliente,
    seguimientos: SeguimientoPanel[] | undefined,
    trabajadorId: number | undefined,
    limite: number,
    desplazar: number,
    texto?: string,
  ) {
    const parametros: {
      p_seguimientos?: string[];
      p_trabajador_id?: number;
      p_limite?: number;
      p_desplazar?: number;
      p_texto?: string;
    } = {
      p_seguimientos: seguimientos,
      p_trabajador_id: trabajadorId,
      p_limite: limite,
      p_desplazar: desplazar,
    };
    // No enviar la clave cuando no hay texto: las pruebas del panel comparan los
    // argumentos exactos de la RPC.
    if (texto !== undefined) parametros.p_texto = texto;

    const { data, error } = await cliente.rpc('buscar_prestamos', parametros);
    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);
    return data ?? [];
  }
}

type FilaPrestamo = Awaited<ReturnType<PrestamosService['buscar']>>[number];

function totalDe(filas: FilaPrestamo[]) {
  return filas.length > 0 ? Number(filas[0].total_resultados) : 0;
}

function aPrestamoPanel(fila: FilaPrestamo): PrestamoPanel {
  return {
    id: Number(fila.prestamo_id),
    folio: fila.folio,
    trabajadorId: fila.trabajador_id == null ? null : Number(fila.trabajador_id),
    custodio: fila.custodio,
    herramienta: fila.herramienta,
    codigo: fila.codigo,
    modelo: fila.modelo,
    numeroSerie: fila.numero_serie,
    prestadoEn: fila.prestado_en,
    fechaPrevista: fila.fecha_prevista,
    seguimiento: fila.seguimiento,
    diasRestantes: fila.dias_restantes ?? null,
    diasRetraso: fila.dias_retraso ?? null,
  };
}

function aPrestamoHistorial(fila: FilaPrestamo): PrestamoHistorial {
  return {
    ...aPrestamoPanel(fila),
    devueltoEn: fila.devuelto_en ?? null,
    condicion: fila.condicion ?? null,
    cumplimiento: cumplimientoDe(fila),
  };
}

// El seguimiento de la vista ya distingue los activos y robo/extravío; para los
// devueltos, el cumplimiento depende de si la entrega fue después de la fecha
// prevista. dias_retraso cuenta días calendario: un préstamo devuelto el mismo
// día pero más tarde tiene dias_retraso 0 y aun así es CON_RETRASO.
function cumplimientoDe(fila: {
  seguimiento: string;
  dias_retraso: number | null;
  devuelto_en: string | null;
  fecha_prevista: string;
}): CumplimientoPrestamo {
  if (fila.seguimiento === 'DEVUELTO') {
    const devuelto = fila.devuelto_en ? new Date(fila.devuelto_en).getTime() : null;
    const previsto = new Date(fila.fecha_prevista).getTime();
    const tarde =
      devuelto !== null && Number.isFinite(devuelto) && Number.isFinite(previsto)
        ? devuelto > previsto
        : (fila.dias_retraso ?? 0) > 0;
    return tarde ? 'CON_RETRASO' : 'A_TIEMPO';
  }
  return fila.seguimiento as CumplimientoPrestamo;
}
