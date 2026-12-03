import { Injectable } from '@nestjs/common';
import { LIMITE_LISTA_POR_DEFECTO } from '../../comun/dto/paginacion.dto';
import { parsearErrorBase } from '../../comun/errores/error-negocio';
import { SupabaseService } from '../../supabase/supabase.service';
import { PanelPrestamosDto, SEGUIMIENTOS_PANEL, SeguimientoPanel } from './dto/panel-prestamos.dto';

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

type Cliente = ReturnType<SupabaseService['clienteDeUsuario']>;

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

    const [filas, ...totales] = await Promise.all([
      this.buscar(cliente, seguimientos, dto.trabajadorId, porPagina, (pagina - 1) * porPagina),
      // Una fila basta: cada fila trae el total de su seguimiento.
      ...SEGUIMIENTOS_PANEL.map((s) => this.buscar(cliente, [s], dto.trabajadorId, 1, 0)),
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

  private async buscar(
    cliente: Cliente,
    seguimientos: SeguimientoPanel[],
    trabajadorId: number | undefined,
    limite: number,
    desplazar: number,
  ) {
    const { data, error } = await cliente.rpc('buscar_prestamos', {
      p_seguimientos: seguimientos,
      p_trabajador_id: trabajadorId,
      p_limite: limite,
      p_desplazar: desplazar,
    });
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
