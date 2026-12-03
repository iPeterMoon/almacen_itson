import { Injectable } from '@nestjs/common';
import { parsearErrorBase } from '../../comun/errores/error-negocio';
import { SupabaseService } from '../../supabase/supabase.service';
import type { Database } from '../../supabase/tipos-base';

// Fila que devuelve la RPC obtener_notificaciones (avisos sin leer del usuario).
type FilaNotificacion =
  Database['public']['Functions']['obtener_notificaciones']['Returns'][number];

// Aviso tal como lo consume la app. La base guarda snake_case; el contrato REST
// usa camelCase, igual que el resto de la API.
export interface Notificacion {
  id: number;
  tipo: string;
  titulo: string;
  mensaje: string;
  referenciaTipo: string;
  referenciaId: number;
  fechaAviso: string;
  leidaEn: string | null;
  creadoEn: string;
}

export interface NotificacionesDelUsuario {
  notificaciones: Notificacion[];
  noLeidas: number;
}

export interface ResultadoMarcarLeidas {
  actualizadas: number;
  noLeidas: number;
}

// Módulo 5 Alertas. La generación de avisos de préstamos vencidos vive en la
// función obtener_notificaciones: la base decide qué está vencido y evita repetir
// el mismo aviso el mismo día. El servidor solo traduce la respuesta y marca los
// avisos como leídos con el token del usuario (RLS limita a los propios).
@Injectable()
export class AlertasService {
  constructor(private readonly supabase: SupabaseService) {}

  // HU10 E4: al abrir el sistema la app llama aquí. La RPC también crea los avisos
  // del día para los préstamos vencidos de los campus del usuario.
  async listar(token: string): Promise<NotificacionesDelUsuario> {
    const { data, error } = await this.supabase
      .clienteDeUsuario(token)
      .rpc('obtener_notificaciones');

    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);

    // La RPC ya devuelve solo los no leídos, ordenados del más reciente al más
    // antiguo; el conteo es el tamaño de esa lista y no requiere otra consulta.
    const notificaciones = (data ?? []).map(aNotificacion);
    return { notificaciones, noLeidas: notificaciones.length };
  }

  // Marca como leído un aviso (id) o todos los no leídos del usuario (sin id).
  // Aunque RLS ya lo impide, se filtra por usuario_id: si el id pertenece a otra
  // persona, no se actualiza nada y la respuesta no revela si existe.
  async marcarLeidas(
    token: string,
    usuarioId: string,
    id?: number,
  ): Promise<ResultadoMarcarLeidas> {
    const cliente = this.supabase.clienteDeUsuario(token);

    const consulta = cliente
      .from('notificaciones')
      .update({ leida_en: new Date().toISOString() })
      .eq('usuario_id', usuarioId)
      .is('leida_en', null);

    const { data, error } = await (id === undefined ? consulta : consulta.eq('id', id)).select(
      'id',
    );
    if (error) throw parsearErrorBase(error.message) ?? new Error(error.message);

    // Se devuelve el conteo restante para que la app actualice el badge sin
    // volver a pedir la lista completa.
    const { count, error: errorConteo } = await cliente
      .from('notificaciones')
      .select('id', { count: 'exact', head: true })
      .eq('usuario_id', usuarioId)
      .is('leida_en', null);
    if (errorConteo) throw parsearErrorBase(errorConteo.message) ?? new Error(errorConteo.message);

    return { actualizadas: (data ?? []).length, noLeidas: count ?? 0 };
  }
}

function aNotificacion(fila: FilaNotificacion): Notificacion {
  return {
    id: Number(fila.id),
    tipo: fila.tipo,
    titulo: fila.titulo,
    mensaje: fila.mensaje,
    referenciaTipo: fila.referencia_tipo,
    referenciaId: Number(fila.referencia_id),
    fechaAviso: fila.fecha_aviso,
    leidaEn: fila.leida_en,
    creadoEn: fila.creado_en,
  };
}
