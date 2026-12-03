import { ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { IsIn, IsInt, IsOptional, Max, Min } from 'class-validator';
import { LIMITE_LISTA_MAXIMO, LIMITE_LISTA_POR_DEFECTO } from '../../../comun/dto/paginacion.dto';

// Seguimientos de un préstamo activo, como los calcula vista_seguimiento_prestamos.
// El panel (HU10 E1-E3) solo muestra préstamos activos: los devueltos y los de
// robo/extravío van en el historial.
export const SEGUIMIENTOS_PANEL = ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'] as const;
export type SeguimientoPanel = (typeof SEGUIMIENTOS_PANEL)[number];

// Filtros del panel de préstamos activos (AI-110). Todo es opcional: sin filtros
// lista todos los préstamos activos de los campus del usuario.
export class PanelPrestamosDto {
  @ApiPropertyOptional({
    enum: SEGUIMIENTOS_PANEL,
    example: 'VENCIDO',
    description:
      'Seguimiento del préstamo: VIGENTE, PROXIMO_A_VENCER (queda un día o menos) o ' +
      'VENCIDO. Ausente: los tres.',
  })
  @IsOptional()
  @IsIn(SEGUIMIENTOS_PANEL)
  estado?: SeguimientoPanel;

  @ApiPropertyOptional({
    example: 15,
    description: 'Id del trabajador custodio. Ausente: todos los custodios.',
  })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  trabajadorId?: number;

  @ApiPropertyOptional({ example: 1, default: 1 })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  pagina?: number;

  @ApiPropertyOptional({
    example: LIMITE_LISTA_POR_DEFECTO,
    default: LIMITE_LISTA_POR_DEFECTO,
    maximum: LIMITE_LISTA_MAXIMO,
  })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(LIMITE_LISTA_MAXIMO)
  porPagina?: number;
}
