import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import {
  IsIn,
  IsISO8601,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  ValidateIf,
} from 'class-validator';
import { LARGO_COMENTARIO } from '../../../comun/dto/limites';

// Dictamen físico con el que regresa el activo (HU9 E1-E3).
export const CONDICIONES_DEVOLUCION = ['BUEN_ESTADO', 'DANADO'] as const;
export type CondicionDevolucion = (typeof CONDICIONES_DEVOLUCION)[number];

// La app manda las firmas en base64 dentro de la misma petición. El servicio las
// valida por contenido, las sube al bucket privado y pasa sus rutas a la RPC.
export class RegistrarDevolucionDto {
  @ApiProperty({
    enum: CONDICIONES_DEVOLUCION,
    example: 'DANADO',
    description: 'Estado físico en el que regresa el activo.',
  })
  @IsIn(CONDICIONES_DEVOLUCION)
  condicion: CondicionDevolucion;

  @ApiPropertyOptional({
    example: 'Broca trabada',
    description: 'Obligatoria cuando la condición es DANADO.',
  })
  // Un texto vacío en buen estado se trata como ausente; si está dañado, la
  // validación de obligatoriedad sí lo rechaza.
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' && value.trim() === '' ? undefined : value,
  )
  @ValidateIf(
    (dto: RegistrarDevolucionDto) =>
      dto.condicion === 'DANADO' || dto.descripcionDano !== undefined,
  )
  @IsString()
  @IsNotEmpty({ message: 'Describe el daño o la falla.' })
  @Matches(/\S/, { message: 'Describe el daño o la falla.' })
  @MaxLength(LARGO_COMENTARIO)
  descripcionDano?: string;

  @ApiPropertyOptional({ example: 'Se entregó con estuche' })
  @IsOptional()
  @IsString()
  @MaxLength(LARGO_COMENTARIO)
  observaciones?: string;

  @ApiPropertyOptional({
    example: '2026-11-25T16:30:00.000Z',
    description:
      'Fecha y hora de la devolución (ISO 8601 con zona). Ausente: la hora actual. No puede ' +
      'ser futura ni anterior al préstamo (FECHA_DEVOLUCION_INVALIDA, 422).',
  })
  @IsOptional()
  @IsISO8601({ strict: true }, { message: 'La fecha de devolución no es válida.' })
  devueltoEn?: string;

  @ApiProperty({
    example: 'data:image/png;base64,iVBORw0KGgo...',
    description:
      'Firma del trabajador que regresa el equipo, en base64 o data URL. ' +
      'PNG, JPG o WebP de hasta 500 KB.',
  })
  @IsString()
  @IsNotEmpty({ message: 'La firma de quien entrega es obligatoria.' })
  firmaEntrega: string;

  @ApiProperty({
    example: 'data:image/png;base64,iVBORw0KGgo...',
    description:
      'Firma del almacenista que recibe el equipo, en base64 o data URL. ' +
      'PNG, JPG o WebP de hasta 500 KB.',
  })
  @IsString()
  @IsNotEmpty({ message: 'La firma de quien recibe es obligatoria.' })
  firmaRecibe: string;
}
