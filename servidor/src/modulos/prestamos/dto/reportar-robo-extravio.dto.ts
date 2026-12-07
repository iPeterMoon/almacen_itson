import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import {
  IsIn,
  IsISO8601,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  ValidateBy,
  type ValidationArguments,
} from 'class-validator';
import { LARGO_COMENTARIO } from '../../../comun/dto/limites';

// Tipo de incidente (columna reportes_robo_extravio.tipo).
export const TIPOS_INCIDENTE = ['ROBO', 'EXTRAVIO'] as const;
export type TipoIncidente = (typeof TIPOS_INCIDENTE)[number];

// Mismo límite que el CHECK reportes_robo_extravio_lugar_ck.
const LARGO_LUGAR = 100;

// Mismo límite que el CHECK reportes_robo_extravio_declaracion_ck (migración
// 20261118000016_limites_texto): si el DTO dejara pasar más, la RPC rompería el
// CHECK y la API respondería 500 en lugar de 400.
const LARGO_DECLARACION = LARGO_COMENTARIO;

const FALTA_DECLARACION = 'Captura la declaración del trabajador.';
const DECLARACION_LARGA = `La declaración no puede pasar de ${LARGO_DECLARACION} caracteres.`;

// Una sola regla con un solo mensaje. Con IsString, IsNotEmpty y MaxLength por
// separado, una declaración ausente respondía tres mensajes, uno de ellos "no puede
// pasar de 255 caracteres", que confunde.
function DeclaracionValida() {
  return ValidateBy({
    name: 'declaracionValida',
    validator: {
      validate: (valor: unknown) =>
        typeof valor === 'string' && valor !== '' && valor.length <= LARGO_DECLARACION,
      defaultMessage: ({ value }: ValidationArguments) =>
        typeof value === 'string' && value.length > LARGO_DECLARACION
          ? DECLARACION_LARGA
          : FALTA_DECLARACION,
    },
  });
}

// La hora del incidente solo se acepta junto con la fecha del incidente.
function ConFechaIncidente() {
  return ValidateBy({
    name: 'conFechaIncidente',
    validator: {
      validate: (_valor: unknown, args: ValidationArguments) =>
        (args.object as { fechaIncidente?: unknown }).fechaIncidente !== undefined,
      defaultMessage: () => 'Indica la fecha del incidente junto con la hora.',
    },
  });
}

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
  @DeclaracionValida()
  declaracion: string;

  // AI-103: datos del incidente del formulario. Son opcionales para no romper a los
  // clientes que solo mandan la declaración; la RPC valida las fechas contra el
  // préstamo (FECHA_INCIDENTE_INVALIDA, 422).
  @ApiPropertyOptional({ enum: TIPOS_INCIDENTE, example: 'ROBO' })
  @IsOptional()
  @IsIn(TIPOS_INCIDENTE, { message: 'Indica si fue robo o extravío.' })
  tipo?: TipoIncidente;

  @ApiPropertyOptional({
    example: '2026-11-24',
    description:
      'Día del incidente (AAAA-MM-DD, hora de Hermosillo). No futuro ni anterior al préstamo.',
  })
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/, { message: 'La fecha del incidente debe ser AAAA-MM-DD.' })
  @IsISO8601({ strict: true }, { message: 'La fecha del incidente no es válida.' })
  fechaIncidente?: string;

  @ApiPropertyOptional({
    example: '14:30',
    description: 'Hora del incidente (HH:MM, 24 h). Solo junto con fechaIncidente.',
  })
  @IsOptional()
  @Matches(/^([01]\d|2[0-3]):[0-5]\d$/, { message: 'La hora del incidente debe ser HH:MM.' })
  // Sin fecha la hora no tiene sentido: se rechaza aquí (400) en lugar de dejar que
  // la base responda 422.
  @ConFechaIncidente()
  horaIncidente?: string;

  @ApiPropertyOptional({
    example: 'Estacionamiento norte',
    maxLength: LARGO_LUGAR,
    description: 'Dónde ocurrió el robo o extravío.',
  })
  @Transform(({ value }: { value: unknown }) => {
    if (typeof value !== 'string') return value;
    const limpio = value.trim();
    return limpio === '' ? undefined : limpio;
  })
  @IsOptional()
  @IsString()
  @MaxLength(LARGO_LUGAR, {
    message: `El lugar no puede pasar de ${LARGO_LUGAR} caracteres.`,
  })
  lugar?: string;
}
