import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import {
  IsIn,
  IsInt,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';
import { PATRON_TEXTO_BUSQUEDA } from '../../../comun/dto/paginacion.dto';
import { SEGUIMIENTOS_PANEL, type SeguimientoPanel } from './panel-prestamos.dto';

// De qué pantalla se exporta. Sin filtros, el panel lista solo los préstamos
// activos y el historial todos (activos, devueltos y robo/extravío): la misma
// consulta vacía no basta para saber cuáles exportar.
export const VISTAS_EXPORTACION = ['panel', 'historial'] as const;
export type VistaExportacion = (typeof VISTAS_EXPORTACION)[number];

// Filtros de GET /prestamos/exportar (AI-112): los mismos del panel (estado y
// trabajadorId) y del historial (q), sin paginación. Se pueden combinar.
export class ExportarPrestamosDto {
  @ApiProperty({
    enum: VISTAS_EXPORTACION,
    example: 'panel',
    description:
      'Pantalla desde la que se exporta. panel: solo préstamos activos. historial: ' +
      'activos, devueltos y robo/extravío.',
  })
  @IsIn(VISTAS_EXPORTACION)
  vista!: VistaExportacion;

  @ApiPropertyOptional({
    enum: SEGUIMIENTOS_PANEL,
    example: 'VENCIDO',
    description: 'Igual que en el panel: VIGENTE, PROXIMO_A_VENCER o VENCIDO. Ausente: sin filtro.',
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

  @ApiPropertyOptional({
    example: 'taladro',
    minLength: 2,
    maxLength: 100,
    description:
      'Igual que en el historial: código del activo, herramienta o custodio, parcial y sin ' +
      'distinguir mayúsculas ni acentos. Vacío o ausente: sin filtro.',
  })
  @Transform(({ value }: { value: unknown }) => {
    if (typeof value !== 'string') return value;
    const limpio = value.trim();
    return limpio === '' ? undefined : limpio;
  })
  @IsOptional()
  @IsString()
  @MinLength(2)
  @MaxLength(100)
  @Matches(PATRON_TEXTO_BUSQUEDA, {
    message: "El texto solo puede tener letras, números, espacios y los signos . - / # '",
  })
  q?: string;
}
