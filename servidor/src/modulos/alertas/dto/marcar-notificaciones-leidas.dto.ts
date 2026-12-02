import { ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { IsInt, IsOptional, Min } from 'class-validator';

// PATCH /notificaciones/leidas: con id se marca un aviso; sin id (o con body
// vacío) se marcan todos los no leídos del usuario autenticado.
export class MarcarNotificacionesLeidasDto {
  @ApiPropertyOptional({
    description: 'Id del aviso a marcar. Si se omite, se marcan todos los no leídos.',
    example: 12,
    minimum: 1,
  })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  id?: number;
}
