import { ApiProperty } from '@nestjs/swagger';
import { Transform } from 'class-transformer';
import { ValidateBy, type ValidationArguments } from 'class-validator';
import { LARGO_COMENTARIO } from '../../../comun/dto/limites';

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
}
