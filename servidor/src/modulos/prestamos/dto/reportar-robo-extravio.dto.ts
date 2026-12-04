import { ApiProperty } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { IsNotEmpty, IsString, MaxLength } from 'class-validator';
import { LARGO_DECLARACION } from '../../../comun/dto/limites';

// Reporte de robo o extravío de un activo prestado (HU9 E4, AI-99).
export class ReportarRoboExtravioDto {
  @ApiProperty({
    example: 'Me robaron el taladro del carro el martes en el estacionamiento.',
    maxLength: LARGO_DECLARACION,
    description:
      'Lo que declara el trabajador sobre el robo o la pérdida. Obligatoria; se quitan ' +
      'los espacios de las orillas. Sin mínimo: "Se perdió" es válida.',
  })
  // Se recorta antes de validar: solo espacios cuenta como vacía y el límite se mide
  // sobre el texto que se guarda (la RPC también lo recorta).
  @Transform(({ value }: { value: unknown }) => (typeof value === 'string' ? value.trim() : value))
  @IsString({ message: 'Captura la declaración del trabajador.' })
  @IsNotEmpty({ message: 'Captura la declaración del trabajador.' })
  @MaxLength(LARGO_DECLARACION, {
    message: `La declaración no puede pasar de ${LARGO_DECLARACION} caracteres.`,
  })
  declaracion: string;
}
