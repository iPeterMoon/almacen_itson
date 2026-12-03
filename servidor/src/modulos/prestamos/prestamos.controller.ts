import { Controller, Get, Query } from '@nestjs/common';
import {
  ApiBadRequestResponse,
  ApiBearerAuth,
  ApiOkResponse,
  ApiOperation,
  ApiTags,
} from '@nestjs/swagger';
import { UsuarioActual } from '../../comun/decoradores/usuario-actual.decorator';
import type { UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { PanelPrestamosDto } from './dto/panel-prestamos.dto';
import { PrestamosService } from './prestamos.service';

@ApiTags('Préstamos')
@ApiBearerAuth()
@Controller('prestamos')
export class PrestamosController {
  constructor(private readonly prestamos: PrestamosService) {}

  // Sin @Roles, igual que el historial de boletas: buscar_prestamos limita los
  // préstamos a los campus del usuario.
  @Get()
  @ApiOperation({
    summary: 'Panel de préstamos activos con filtros por estado y custodio (HU10)',
    description:
      'Préstamos activos de los campus del usuario, del más reciente al más antiguo. ' +
      'Filtros: estado (VIGENTE, PROXIMO_A_VENCER cuando queda un día o menos, VENCIDO) y ' +
      'trabajadorId del custodio; pagina y porPagina (8 por defecto, máximo 50). ' +
      'diasRestantes viene en VIGENTE y PROXIMO_A_VENCER; diasRetraso en VENCIDO. ' +
      '`conteos` trae cuántos préstamos hay de cada estado para los indicadores: respeta ' +
      'el custodio pero no el estado elegido. `total` es el de los préstamos que cumplen ' +
      'los filtros. Sin coincidencias responde 200 con datos [] y total 0.',
  })
  @ApiOkResponse({
    description: 'Página del panel con los conteos por estado.',
    schema: {
      example: {
        datos: [
          {
            id: 40,
            folio: 'PRE-2026-0040',
            trabajadorId: 15,
            custodio: 'Juan Pérez Soto',
            herramienta: 'Taladro inalámbrico',
            codigo: 'TAL-001',
            modelo: 'DCD771',
            numeroSerie: 'SN-TAL-001',
            prestadoEn: '2026-11-25T16:00:00.000Z',
            fechaPrevista: '2026-11-30T16:00:00.000Z',
            seguimiento: 'VENCIDO',
            diasRestantes: null,
            diasRetraso: 2,
          },
        ],
        total: 3,
        pagina: 1,
        porPagina: 8,
        conteos: { VIGENTE: 5, PROXIMO_A_VENCER: 1, VENCIDO: 3 },
      },
    },
  })
  @ApiBadRequestResponse({
    description: 'Estado desconocido, trabajadorId inválido o paginación fuera de rango.',
    schema: {
      example: {
        codigo: 'PETICION_INVALIDA',
        mensaje: 'La petición tiene datos inválidos.',
        detalles: [
          'estado must be one of the following values: VIGENTE, PROXIMO_A_VENCER, VENCIDO',
        ],
      },
    },
  })
  panel(@UsuarioActual() usuario: UsuarioAutenticado, @Query() dto: PanelPrestamosDto) {
    return this.prestamos.panel(usuario.token, dto);
  }
}
