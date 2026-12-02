import { Body, Controller, Get, HttpCode, HttpStatus, Patch } from '@nestjs/common';
import { ApiBearerAuth, ApiBody, ApiOkResponse, ApiOperation, ApiTags } from '@nestjs/swagger';
import { UsuarioActual } from '../../comun/decoradores/usuario-actual.decorator';
import type { UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { AlertasService } from './alertas.service';
import { MarcarNotificacionesLeidasDto } from './dto/marcar-notificaciones-leidas.dto';

// Módulo 5 Alertas (HU10 E4). Sin @Roles: cualquier usuario autenticado ve sus
// propios avisos y RLS impide leer o modificar los de otra persona.
@ApiTags('Alertas')
@ApiBearerAuth()
@Controller('notificaciones')
export class NotificacionesController {
  constructor(private readonly alertas: AlertasService) {}

  @Get()
  @ApiOperation({
    summary: 'Avisos no leídos del usuario',
    description:
      'Llama a obtener_notificaciones: genera una vez al día los avisos de préstamos ' +
      'vencidos de los campus del usuario y devuelve solo los que siguen sin leer, del ' +
      'más reciente al más antiguo. `noLeidas` es el conteo para el badge de la app.',
  })
  @ApiOkResponse({
    description: 'Avisos no leídos y su conteo.',
    schema: {
      example: {
        notificaciones: [
          {
            id: 12,
            tipo: 'PRESTAMO_VENCIDO',
            titulo: 'Préstamo vencido',
            mensaje: 'Taladro TAL-001 con Juan Pérez Soto · 2 día(s) de retraso',
            referenciaTipo: 'prestamos',
            referenciaId: 40,
            fechaAviso: '2026-12-02',
            leidaEn: null,
            creadoEn: '2026-12-02T15:30:00.000Z',
          },
        ],
        noLeidas: 1,
      },
    },
  })
  listar(@UsuarioActual() usuario: UsuarioAutenticado) {
    return this.alertas.listar(usuario.token);
  }

  @Patch('leidas')
  @HttpCode(HttpStatus.OK)
  @ApiOperation({
    summary: 'Marca avisos como leídos',
    description:
      'Con `id` marca solo ese aviso. Sin body, o con un body vacío, marca todos los ' +
      'avisos no leídos del usuario. Si el id no existe o es de otra persona, ' +
      '`actualizadas` es 0 para no revelar información. `noLeidas` es el conteo que queda.',
  })
  @ApiBody({ type: MarcarNotificacionesLeidasDto, required: false })
  @ApiOkResponse({
    description: 'Avisos actualizados y conteo restante.',
    schema: { example: { actualizadas: 1, noLeidas: 2 } },
  })
  marcarLeidas(
    @UsuarioActual() usuario: UsuarioAutenticado,
    @Body() dto: MarcarNotificacionesLeidasDto = {},
  ) {
    return this.alertas.marcarLeidas(usuario.token, usuario.id, dto.id);
  }
}
