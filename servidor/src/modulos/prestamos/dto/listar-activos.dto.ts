import { ApiPropertyOptional } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsBoolean, IsIn, IsOptional } from 'class-validator';
import { BusquedaPaginadaDto } from '../../../comun/dto/paginacion.dto';

// Estados de un activo; deben coincidir con el check de public.activos.estado.
export const ESTADOS_ACTIVO = [
  'DISPONIBLE',
  'EN_PRESTAMO',
  'EN_REPARACION',
  'ROBO_EXTRAVIO',
  'DE_BAJA',
] as const;
export type EstadoActivo = (typeof ESTADOS_ACTIVO)[number];

// Estados que sigue mostrando el buscador de la boleta: los que están en uso en el
// almacén. Los de baja, robo/extravío o en reparación no se ofrecen (AI-44).
export const ESTADOS_VIGENTES: readonly EstadoActivo[] = ['DISPONIBLE', 'EN_PRESTAMO'];

// "true"/"false" del query string a booleano; cualquier otro valor falla en @IsBoolean.
const aBooleano = ({ value }: { value: unknown }) => {
  if (value === 'true') return true;
  if (value === 'false') return false;
  return value;
};

// Búsqueda de activos por código, nombre o número de serie (HU8). Con "estado"
// o con "soloPrestables" la app pide solo los DISPONIBLE; con "soloVigentes", los
// DISPONIBLE y EN_PRESTAMO (buscador de la boleta).
export class ListarActivosDto extends BusquedaPaginadaDto {
  @ApiPropertyOptional({ enum: ESTADOS_ACTIVO, example: 'DISPONIBLE' })
  @IsOptional()
  @IsIn(ESTADOS_ACTIVO)
  estado?: EstadoActivo;

  @ApiPropertyOptional({
    example: true,
    default: false,
    description: 'true: solo activos DISPONIBLE, para el autocompletado de la boleta.',
  })
  @Transform(aBooleano)
  @IsOptional()
  @IsBoolean()
  soloPrestables?: boolean;

  @ApiPropertyOptional({
    example: true,
    default: false,
    description:
      'true: solo activos DISPONIBLE o EN_PRESTAMO; excluye los de baja, robo/extravío ' +
      'y en reparación. Lo usa el buscador de activos de la boleta.',
  })
  @Transform(aBooleano)
  @IsOptional()
  @IsBoolean()
  soloVigentes?: boolean;
}

// Estados que de verdad se consultan; lista vacía = sin filtro. soloPrestables
// prevalece, luego soloVigentes y al final estado, para no combinar filtros
// contradictorios. La usan el servicio y la caché, así comparten la misma clave.
export function estadosAFiltrar(dto: ListarActivosDto): readonly EstadoActivo[] {
  if (dto.soloPrestables) return ['DISPONIBLE'];
  if (dto.soloVigentes) return ESTADOS_VIGENTES;
  return dto.estado ? [dto.estado] : [];
}
