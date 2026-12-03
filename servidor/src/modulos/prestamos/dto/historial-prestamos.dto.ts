import { ApiPropertyOptional } from '@nestjs/swagger';
import { Transform, Type } from 'class-transformer';
import {
  IsInt,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  MinLength,
} from 'class-validator';
import {
  LIMITE_LISTA_MAXIMO,
  LIMITE_LISTA_POR_DEFECTO,
  PATRON_TEXTO_BUSQUEDA,
} from '../../../comun/dto/paginacion.dto';

// Búsqueda del historial de préstamos (HU10). No filtra por estado ni custodio:
// el panel ya cubre los activos; aquí se listan activos, devueltos y robo/extravío.
export class HistorialPrestamosDto {
  @ApiPropertyOptional({
    example: 'taladro',
    minLength: 2,
    maxLength: 100,
    description:
      'Código del activo, herramienta o custodio, parcial y sin distinguir mayúsculas ni ' +
      'acentos. Vacío o ausente: sin filtro.',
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
