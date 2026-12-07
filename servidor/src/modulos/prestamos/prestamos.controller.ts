import {
  BadRequestException,
  Body,
  Controller,
  Get,
  Param,
  ParseIntPipe,
  Post,
  Query,
  Res,
} from '@nestjs/common';
import {
  ApiBadRequestResponse,
  ApiBearerAuth,
  ApiConflictResponse,
  ApiCreatedResponse,
  ApiForbiddenResponse,
  ApiNotFoundResponse,
  ApiOkResponse,
  ApiOperation,
  ApiProduces,
  ApiTags,
  ApiUnprocessableEntityResponse,
} from '@nestjs/swagger';
import type { Response } from 'express';
import { Roles } from '../../comun/decoradores/roles.decorator';
import { UsuarioActual } from '../../comun/decoradores/usuario-actual.decorator';
import { LARGO_COMENTARIO } from '../../comun/dto/limites';
import { fechaHoraHermosillo, TIPO_CONTENIDO_XLSX } from '../../comun/excel/libro-excel';
import { Rol } from '../../comun/tipos/usuario-autenticado';
import type { UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { DevolucionesService } from './devoluciones.service';
import { ExportarPrestamosDto } from './dto/exportar-prestamos.dto';
import { HistorialPrestamosDto } from './dto/historial-prestamos.dto';
import { PanelPrestamosDto } from './dto/panel-prestamos.dto';
import { PrestamosActivosDto } from './dto/prestamos-activos.dto';
import { RegistrarDevolucionDto } from './dto/registrar-devolucion.dto';
import { ReportarRoboExtravioDto } from './dto/reportar-robo-extravio.dto';
import { LIMITE_EXPORTACION_PRESTAMOS, PrestamosService } from './prestamos.service';
import { RoboExtravioService } from './robo-extravio.service';

@ApiTags('Préstamos')
@ApiBearerAuth()
@Controller('prestamos')
export class PrestamosController {
  constructor(
    private readonly prestamos: PrestamosService,
    private readonly devoluciones: DevolucionesService,
    private readonly roboExtravio: RoboExtravioService,
  ) {}

  // Sin @Roles, igual que el historial de boletas: buscar_prestamos limita los
  // préstamos a los campus del usuario.
  @Get()
  @ApiOperation({
    summary: 'Panel de préstamos activos con búsqueda y filtros por estado y custodio (HU10)',
    description:
      'Préstamos activos (no devueltos ni reportados por robo/extravío) de los campus del ' +
      'usuario, del más reciente al más antiguo. Filtros: q busca por código del activo, ' +
      'herramienta o custodio, sin distinguir mayúsculas ni acentos; estado (VIGENTE, ' +
      'PROXIMO_A_VENCER cuando queda un día o menos, VENCIDO) y trabajadorId del custodio; ' +
      'pagina y porPagina (8 por defecto, máximo 50). ' +
      'diasRestantes viene en VIGENTE y PROXIMO_A_VENCER; diasRetraso en VENCIDO. ' +
      '`conteos` trae cuántos préstamos hay de cada estado para los indicadores: respeta ' +
      'la búsqueda y el custodio pero no el estado elegido. `total` es el de los préstamos ' +
      'que cumplen los filtros. Sin coincidencias responde 200 con datos [] y total 0.',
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

  // AI-112. También va antes de @Get(':id'), por la misma razón que el historial.
  @Get('exportar')
  @ApiOperation({
    summary: 'Exporta los préstamos del panel o del historial a Excel .xlsx (HU10)',
    description:
      'vista indica la pantalla: panel exporta solo préstamos activos y historial también ' +
      'los devueltos y de robo/extravío. Mismos filtros que esas pantallas (estado, ' +
      'trabajadorId y q), combinables, sin paginar y con un tope de ' +
      `${LIMITE_EXPORTACION_PRESTAMOS} préstamos, del más reciente al más antiguo. Columnas: ` +
      'código, equipo, modelo, serie, solicitante, fecha de préstamo, fecha prevista, fecha ' +
      'de devolución (AAAA-MM-DD HH:MM, Hermosillo), estado y días de retraso. Solo ' +
      'préstamos de los campus del usuario. Sin coincidencias devuelve el archivo solo con ' +
      'la cabecera.',
  })
  @ApiProduces(TIPO_CONTENIDO_XLSX)
  @ApiOkResponse({
    description: 'Archivo .xlsx con los préstamos filtrados.',
    content: {
      [TIPO_CONTENIDO_XLSX]: { schema: { type: 'string', format: 'binary' } },
    },
    headers: {
      'X-Total-Resultados': {
        description:
          'Total de préstamos que coinciden con el filtro; puede superar el tope de filas del archivo.',
        schema: { type: 'integer' },
      },
    },
  })
  @ApiBadRequestResponse({
    description: 'Falta vista o un filtro no es válido.',
    schema: {
      example: {
        codigo: 'PETICION_INVALIDA',
        mensaje: 'La petición tiene datos inválidos.',
        detalles: ['vista must be one of the following values: panel, historial'],
      },
    },
  })
  async exportar(
    @UsuarioActual() usuario: UsuarioAutenticado,
    @Query() dto: ExportarPrestamosDto,
    @Res() respuesta: Response,
  ): Promise<void> {
    const { archivo, total } = await this.prestamos.exportar(usuario.token, dto);
    // Fecha de Hermosillo: con la de UTC, después de las 5 p. m. saldría la de mañana.
    const fecha = fechaHoraHermosillo(new Date().toISOString()).slice(0, 10);
    respuesta.setHeader('Content-Type', TIPO_CONTENIDO_XLSX);
    respuesta.setHeader('Content-Disposition', `attachment; filename="prestamos-${fecha}.xlsx"`);
    respuesta.setHeader('X-Total-Resultados', String(total));
    respuesta.send(archivo);
  }

  // HU9. Sin @Roles, igual que el panel. También va antes de @Get(':id'), por la
  // misma razón que el historial.
  @Get('activos')
  @ApiOperation({
    summary: 'Busca préstamos activos por código, herramienta o solicitante (HU9)',
    description:
      'Solo préstamos en estado ACTIVO (VIGENTE, PROXIMO_A_VENCER o VENCIDO) de los campus ' +
      'del usuario, del más reciente al más antiguo. q busca en el código del activo, el ' +
      'nombre de la herramienta y el solicitante (custodio), parcial y sin distinguir ' +
      'mayúsculas ni acentos; pagina y porPagina (8 por defecto, máximo 50). Cada préstamo ' +
      'trae custodio, herramienta, fecha de préstamo, fecha prevista y días de retraso al ' +
      'día de hoy en Hermosillo: diasRetraso viene en VENCIDO y es null si aún no vence. ' +
      'Sin coincidencias responde 200 con datos [] y total 0.',
  })
  @ApiOkResponse({
    description: 'Página de préstamos activos con el total de coincidencias.',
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
        total: 1,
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
  activos(@UsuarioActual() usuario: UsuarioAutenticado, @Query() dto: PrestamosActivosDto) {
    return this.prestamos.activos(usuario.token, dto);
  }

  @Get(':id')
  @ApiOperation({
    summary: 'Detalle de un préstamo con devolución o reporte de robo (HU10)',
    description:
      'Activo, solicitante, fechas, seguimiento y cumplimiento del préstamo. Si está ' +
      'devuelto incluye `devolucion`; si es robo o extravío incluye `reporteRobo` ' +
      '{ folio, declaracion, reportadoEn, tipo, fechaIncidente, horaIncidente, lugar } ' +
      '(los datos del incidente son null en reportes anteriores). La consulta aplica la ' +
      'RLS por campus: un préstamo de otro campus responde 404.',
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
    return this.prestamos.obtener(usuario.token, this.validarId(id));
  }

  // HU9 E1-E3: dictamen físico, firmas y folio DEV-. La RPC cierra el préstamo y
  // cambia el activo a DISPONIBLE o EN_REPARACION según la condición.
  @Post(':id/devolucion')
  @Roles(Rol.Almacenista, Rol.Supervisor, Rol.SupervisorJefe, Rol.Admin)
  @ApiOperation({
    summary: 'Registra la devolución de un préstamo con firmas y dictamen (HU9)',
    description:
      'Recibe la condición del activo (BUEN_ESTADO o DANADO), la descripción del daño ' +
      '(obligatoria si está dañado), observaciones y las firmas de quien entrega y de quien ' +
      'recibe en base64 (PNG, JPG o WebP de hasta 500 KB cada una). La fecha y hora de la ' +
      'devolución no se captura: es la del servidor al confirmar (HU9 E1). El servidor sube ' +
      'ambas firmas al bucket privado "firmas" y llama a registrar_devolucion. La RPC genera ' +
      'el folio DEV-AAAA-NNNN, calcula los días de retraso en hora de Hermosillo, cierra el ' +
      'préstamo y deja el activo DISPONIBLE o EN_REPARACION. La respuesta incluye devueltoEn, ' +
      'la fecha y hora registrada. Después se descarta la búsqueda cacheada de activos del ' +
      'campus.',
  })
  @ApiCreatedResponse({
    description: 'Devolución registrada.',
    schema: {
      example: {
        devolucionId: 12,
        folio: 'DEV-2026-0001',
        diasRetraso: 2,
        estadoActivo: 'EN_REPARACION',
        devueltoEn: '2026-11-25T16:30:00.000Z',
      },
    },
  })
  @ApiBadRequestResponse({
    description:
      'Cuerpo inválido: condición desconocida, falta una firma o falta la descripción del daño.',
    schema: {
      example: {
        codigo: 'PETICION_INVALIDA',
        mensaje: 'La petición tiene datos inválidos.',
        detalles: ['descripcionDano should not be empty'],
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
  @ApiConflictResponse({
    description: 'El préstamo ya fue devuelto o reportado como robo/extravío.',
    schema: {
      example: {
        codigo: 'PRESTAMO_CERRADO',
        mensaje: 'El préstamo 40 ya está cerrado (devuelto).',
      },
    },
  })
  @ApiUnprocessableEntityResponse({
    description:
      'La base o Storage rechazan la devolución: firmas inválidas o no subidas, descripción ' +
      'requerida o condición inválida.',
    schema: {
      example: {
        codigo: 'FIRMA_INVALIDA',
        mensaje: 'La firma debe ser una imagen PNG, JPG o WebP.',
      },
    },
  })
  @ApiForbiddenResponse({
    description:
      'La cuenta no está activa o la base rechaza la operación sobre el campus del activo.',
    schema: {
      example: {
        codigo: 'CAMPUS_DISTINTO',
        mensaje: 'El activo pertenece a otro campus.',
      },
    },
  })
  registrarDevolucion(
    @UsuarioActual() usuario: UsuarioAutenticado,
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: RegistrarDevolucionDto,
  ) {
    return this.devoluciones.registrar(usuario, this.validarId(id), dto);
  }

  // HU9 E4 (AI-99): el trabajador declara que la herramienta se la robaron o la perdió.
  // La RPC cierra el préstamo y pasa el activo a ROBO_EXTRAVIO.
  @Post(':id/robo-extravio')
  @Roles(Rol.Almacenista, Rol.Supervisor, Rol.SupervisorJefe, Rol.Admin)
  @ApiOperation({
    summary: 'Reporta el robo o extravío de un préstamo con la declaración del trabajador (HU9)',
    description:
      'Recibe la declaración del trabajador (obligatoria, sin mínimo y de hasta ' +
      `${LARGO_COMENTARIO} caracteres; se quitan los espacios de las orillas) y, opcionales, ` +
      'los datos del incidente: tipo (ROBO o EXTRAVIO), fechaIncidente (AAAA-MM-DD), ' +
      'horaIncidente (HH:MM, solo con fecha) y lugar (hasta 100 caracteres). La fecha no puede ' +
      'ser futura ni anterior al préstamo (FECHA_INCIDENTE_INVALIDA, 422). Llama a ' +
      'reportar_robo_extravio: la RPC guarda el reporte, genera el folio ROB-AAAA-NNNN, ' +
      'cierra el préstamo como ROBO_EXTRAVIO y deja el activo en ROBO_EXTRAVIO con su ' +
      'historial. Después se descarta la búsqueda cacheada de activos del campus.',
  })
  @ApiCreatedResponse({
    description: 'Reporte registrado.',
    schema: { example: { folio: 'ROB-2026-0001' } },
  })
  @ApiBadRequestResponse({
    description: 'El id no es válido o la declaración falta, está vacía o es muy larga.',
    schema: {
      example: {
        codigo: 'PETICION_INVALIDA',
        mensaje: 'La petición tiene datos inválidos.',
        detalles: ['Captura la declaración del trabajador.'],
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
  @ApiConflictResponse({
    description: 'El préstamo ya fue devuelto o ya se reportó como robo/extravío.',
    schema: {
      example: {
        codigo: 'PRESTAMO_CERRADO',
        mensaje: 'El préstamo ya está cerrado (devuelto).',
      },
    },
  })
  @ApiForbiddenResponse({
    description:
      'La cuenta no está activa o la base rechaza la operación sobre el campus del activo.',
    schema: {
      example: {
        codigo: 'CAMPUS_DISTINTO',
        mensaje: 'El activo pertenece a otro campus.',
      },
    },
  })
  reportarRoboExtravio(
    @UsuarioActual() usuario: UsuarioAutenticado,
    @Param('id', ParseIntPipe) id: number,
    @Body() dto: ReportarRoboExtravioDto,
  ) {
    return this.roboExtravio.reportar(usuario, this.validarId(id), dto);
  }

  private validarId(id: number): number {
    // ParseIntPipe acepta cualquier cadena de dígitos: un id fuera de 2^53
    // pierde precisión y uno fuera de bigint hace que PostgREST responda 500.
    if (!Number.isSafeInteger(id) || id <= 0) {
      throw new BadRequestException('El id del préstamo no es válido.');
    }
    return id;
  }
}
