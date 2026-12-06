import { Injectable } from '@nestjs/common';
import { ErrorNegocio, parsearErrorBase } from '../../comun/errores/error-negocio';
import { FirmasService } from '../../comun/firmas/firmas.service';
import type { UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { SupabaseService } from '../../supabase/supabase.service';
import { CacheActivosService } from './cache-activos.service';
import { RegistrarDevolucionDto } from './dto/registrar-devolucion.dto';

// Datos mínimos del préstamo que se necesitan antes de subir firmas: el campus
// define la carpeta del bucket y el estado evita cerrar dos veces el préstamo.
interface FilaPrestamoDevolucion {
  campus_id: number;
  estado: string;
}

interface FilaDevolucionRegistrada {
  devolucion_id: number;
  folio: string;
  dias_retraso: number;
  estado_activo: string;
  devuelto_en: string;
}

export interface ResultadoDevolucion {
  devolucionId: number;
  folio: string;
  diasRetraso: number;
  estadoActivo: string;
  // Fecha y hora con la que quedó registrada la devolución (ISO 8601).
  devueltoEn: string;
}

// HU9: registra la devolución de un activo prestado. La base cierra el préstamo,
// genera el folio DEV- y cambia el estado del activo dentro de la RPC; aquí solo se
// suben las firmas, se orquesta la llamada y se descarta la búsqueda cacheada.
@Injectable()
export class DevolucionesService {
  constructor(
    private readonly supabase: SupabaseService,
    private readonly firmas: FirmasService,
    private readonly cacheActivos: CacheActivosService,
  ) {}

  async registrar(
    usuario: UsuarioAutenticado,
    prestamoId: number,
    dto: RegistrarDevolucionDto,
  ): Promise<ResultadoDevolucion> {
    const cliente = this.supabase.clienteDeUsuario(usuario.token);
    const { data, error } = await cliente
      .from('vista_seguimiento_prestamos')
      .select('campus_id, estado')
      .eq('prestamo_id', prestamoId)
      .maybeSingle();

    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);
    if (!data) {
      throw new ErrorNegocio('PRESTAMO_NO_EXISTE', `El préstamo ${prestamoId} no existe.`);
    }

    const prestamo = data as unknown as FilaPrestamoDevolucion;
    // Se revisa antes de subir para no dejar firmas huérfanas si el préstamo ya
    // estaba cerrado. La RPC lo vuelve a validar dentro de su transacción.
    if (prestamo.estado !== 'ACTIVO') {
      throw new ErrorNegocio(
        'PRESTAMO_CERRADO',
        `El préstamo ${prestamoId} ya está cerrado (${prestamo.estado.toLowerCase()}).`,
      );
    }
    if (dto.condicion === 'DANADO' && !dto.descripcionDano?.trim()) {
      throw new ErrorNegocio('DESCRIPCION_REQUERIDA', 'Describe el daño o la falla.');
    }

    const campusId = Number(prestamo.campus_id);
    // Se validan las dos antes de subir para que una firma corrupta no deje la otra
    // como archivo huérfano. Si falla una subida o la RPC después, sí pueden quedar
    // archivos huérfanos: el bucket no permite borrar desde la app.
    this.firmas.validar(dto.firmaEntrega);
    this.firmas.validar(dto.firmaRecibe);
    const [firmaEntrega, firmaRecibe] = await Promise.all([
      this.firmas.subir(usuario.token, dto.firmaEntrega, campusId, 'ENTREGA'),
      this.firmas.subir(usuario.token, dto.firmaRecibe, campusId, 'RECIBE'),
    ]);

    const { data: registrada, error: errorRpc } = await cliente.rpc('registrar_devolucion', {
      p_prestamo_id: prestamoId,
      p_condicion: dto.condicion,
      p_descripcion_dano: dto.descripcionDano,
      p_observaciones: dto.observaciones,
      p_firma_entrega: firmaEntrega.ruta,
      p_firma_recibe: firmaRecibe.ruta,
      // Sin fecha, la base usa la hora actual.
      ...(dto.devueltoEn ? { p_devuelto_en: dto.devueltoEn } : {}),
    });
    if (errorRpc) throw parsearErrorBase(errorRpc.message) ?? new Error(errorRpc.message);

    const fila = registrada?.[0] as FilaDevolucionRegistrada | undefined;
    if (!fila) throw new Error('La base no devolvió la devolución registrada.');

    // El activo pudo pasar de EN_PRESTAMO a DISPONIBLE o EN_REPARACION: se descarta
    // la búsqueda guardada del campus del préstamo y del usuario.
    this.cacheActivos.invalidarCampus(campusId, usuario.campusId);

    return {
      devolucionId: Number(fila.devolucion_id),
      folio: fila.folio,
      diasRetraso: Number(fila.dias_retraso),
      estadoActivo: fila.estado_activo,
      devueltoEn: new Date(fila.devuelto_en).toISOString(),
    };
  }
}
