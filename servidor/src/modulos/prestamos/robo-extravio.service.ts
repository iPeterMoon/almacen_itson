import { Injectable } from '@nestjs/common';
import { ErrorNegocio, parsearErrorBase } from '../../comun/errores/error-negocio';
import type { UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { SupabaseService } from '../../supabase/supabase.service';
import { CacheActivosService } from './cache-activos.service';
import { ReportarRoboExtravioDto } from './dto/reportar-robo-extravio.dto';

// Un solo mensaje para el 404, venga de la consulta previa o de la RPC.
function prestamoNoExiste(prestamoId: number) {
  return new ErrorNegocio('PRESTAMO_NO_EXISTE', `El préstamo ${prestamoId} no existe.`);
}

export interface ResultadoRoboExtravio {
  folio: string;
}

// HU9 E4 (AI-99): reporta el robo o extravío de un activo prestado. La RPC
// reportar_robo_extravio cierra el préstamo, guarda la declaración, genera el folio
// ROB- y pasa el activo a ROBO_EXTRAVIO en una sola transacción; aquí solo se
// orquesta la llamada y se descarta la búsqueda de activos cacheada.
@Injectable()
export class RoboExtravioService {
  constructor(
    private readonly supabase: SupabaseService,
    private readonly cacheActivos: CacheActivosService,
  ) {}

  async reportar(
    usuario: UsuarioAutenticado,
    prestamoId: number,
    dto: ReportarRoboExtravioDto,
  ): Promise<ResultadoRoboExtravio> {
    const cliente = this.supabase.clienteDeUsuario(usuario.token);

    // Solo se necesita el campus para invalidar la caché. Igual que en la devolución,
    // si la RLS no deja ver el préstamo se responde que no existe. El estado no se
    // revisa aquí: antes de la RPC no hay nada que deshacer y ella lo valida dentro
    // de su transacción (PRESTAMO_CERRADO).
    const { data, error } = await cliente
      .from('vista_seguimiento_prestamos')
      .select('campus_id')
      .eq('prestamo_id', prestamoId)
      .maybeSingle();
    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);
    if (!data) throw prestamoNoExiste(prestamoId);
    const campusId = Number((data as { campus_id: number }).campus_id);

    const { data: folio, error: errorRpc } = await cliente.rpc('reportar_robo_extravio', {
      p_prestamo_id: prestamoId,
      p_declaracion: dto.declaracion,
      // AI-103: datos del incidente; los que no lleguen quedan en null.
      ...(dto.tipo ? { p_tipo: dto.tipo } : {}),
      ...(dto.fechaIncidente ? { p_fecha_incidente: dto.fechaIncidente } : {}),
      ...(dto.horaIncidente ? { p_hora_incidente: dto.horaIncidente } : {}),
      ...(dto.lugar ? { p_lugar: dto.lugar } : {}),
    });
    if (errorRpc) {
      const errorBase = parsearErrorBase(errorRpc.message);
      // Si el préstamo deja de ser visible entre la consulta y la RPC, la RPC responde
      // "El préstamo no existe." sin el id: se usa el mismo mensaje de la consulta.
      if (errorBase?.codigo === 'PRESTAMO_NO_EXISTE') throw prestamoNoExiste(prestamoId);
      throw errorBase ?? new Error(errorRpc.message);
    }
    if (typeof folio !== 'string' || folio === '') {
      throw new Error('La base no devolvió el folio del reporte.');
    }

    // El activo pasó de EN_PRESTAMO a ROBO_EXTRAVIO: se descarta la búsqueda guardada
    // del campus del préstamo y del usuario.
    this.cacheActivos.invalidarCampus(campusId, usuario.campusId);

    return { folio };
  }
}
