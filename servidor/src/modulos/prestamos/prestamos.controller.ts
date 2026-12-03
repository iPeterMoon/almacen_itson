import { BadRequestException, Controller, Get, Param, ParseIntPipe, Query } from '@nestjs/common';
import {
  ApiBadRequestResponse,
  ApiBearerAuth,
  ApiNotFoundResponse,
  ApiOkResponse,
  ApiOperation,
  ApiTags,
} from '@nestjs/swagger';
import { UsuarioActual } from '../../comun/decoradores/usuario-actual.decorator';
import type { UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { HistorialPrestamosDto } from './dto/historial-prestamos.dto';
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

  // IMPORTANTE: esta ruta debe declararse antes de @Get(':id'); si no, Nest
  // interpreta "historial" como el id de un préstamo.
  @Get('historial')
  @ApiOperation({
    summary: 'Historial de préstamos con búsqueda por activo, equipo o solicitante (HU10)',
    description:
      'Préstamos de los campus del usuario, del más reciente al más antiguo, en cualquier ' +
      'estado: activos, devueltos y robo/extravío. Busca por código del activo, herramienta ' +
      'o custodio, sin distinguir mayúsculas ni acentos. `seguimiento` es el estado de la ' +
      'vista y `cumplimiento` distingue A_TIEMPO y CON_RETRASO en los devueltos. Sin ' +
      'coincidencias responde 200 con datos [] y total 0.',
  })
  @ApiOkResponse({
    description: 'Página del historial con el total de coincidencias.',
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
            devueltoEn: null,
            condicion: null,
            seguimiento: 'VENCIDO',
            cumplimiento: 'VENCIDO',
            diasRestantes: null,
            diasRetraso: 2,
          },
        ],
        total: 12,
        pagina: 1,
        porPagina: 8,
      },
    },
  })
  @ApiBadRequestResponse({
    description: 'Texto de búsqueda inválido o paginación fuera de rango.',
    schema: {
      example: {
        codigo: 'PETICION_INVALIDA',
        mensaje: 'La petición tiene datos inválidos.',
        detalles: ['q must be longer than or equal to 2 characters'],
      },
    },
  })
  historial(@UsuarioActual() usuario: UsuarioAutenticado, @Query() dto: HistorialPrestamosDto) {
    return this.prestamos.historial(usuario.token, dto);
  }

  @Get(':id')
  @ApiOperation({
    summary: 'Detalle de un préstamo con devolución o reporte de robo (HU10)',
    description:
      'Activo, solicitante, fechas, seguimiento y cumplimiento del préstamo. Si está ' +
      'devuelto incluye `devolucion`; si es robo o extravío incluye `reporteRobo`. La ' +
      'consulta aplica la RLS por campus: un préstamo de otro campus responde 404.',
  })
  @ApiOkResponse({
    description: 'Detalle del préstamo.',
    schema: {
      example: {
        id: 40,
        folio: 'PRE-2026-0040',
        boletaFolio: 'BOL-2026-0045',
        numeroSolicitud: 'SOL-2026-008',
        campusId: 1,
        estado: 'DEVUELTO',
        seguimiento: 'DEVUELTO',
        cumplimiento: 'CON_RETRASO',
        diasRestantes: null,
        diasRetraso: 2,
        activo: {
          id: 4,
          codigo: 'TAL-001',
          nombre: 'Taladro inalámbrico',
          modelo: 'DCD771',
          numeroSerie: 'SN-TAL-001',
        },
        solicitante: { trabajadorId: 15, nombre: 'Juan Pérez Soto' },
        prestadoEn: '2026-11-20T10:00:00.000Z',
        fechaPrevista: '2026-11-23T10:00:00.000Z',
        devueltoEn: '2026-11-25T09:30:00.000Z',
        diasPrestamo: 3,
        devolucion: {
          folio: 'DEV-2026-0010',
          devueltoEn: '2026-11-25T09:30:00.000Z',
          condicion: 'BUEN_ESTADO',
          descripcionDano: null,
          observaciones: 'Se entregó con estuche',
          diasRetraso: 2,
        },
        reporteRobo: null,
      },
    },
  })
  @ApiBadRequestResponse({
    description: 'El id no es un número entero positivo válido.',
    schema: {
      example: {
        codigo: 'PETICION_INVALIDA',
        mensaje: 'El id del préstamo no es válido.',
      },
    },
  })
  @ApiNotFoundResponse({
    description: 'El préstamo no existe o es de otro campus.',
    schema: {
      example: {
        codigo: 'PRESTAMO_NO_EXISTE',
        mensaje: 'El préstamo 40 no existe.',
      },
    },
  })
  obtener(@UsuarioActual() usuario: UsuarioAutenticado, @Param('id', ParseIntPipe) id: number) {
    // ParseIntPipe acepta cualquier cadena de dígitos: un id fuera de 2^53
    // pierde precisión y uno fuera de bigint hace que PostgREST responda 500.
    if (!Number.isSafeInteger(id) || id <= 0) {
      throw new BadRequestException('El id del préstamo no es válido.');
    }
    return this.prestamos.obtener(usuario.token, id);
  }
}
