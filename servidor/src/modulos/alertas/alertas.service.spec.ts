import { ErrorNegocio } from '../../comun/errores/error-negocio';
import { crearSupabaseFalso, RespuestaFalsa } from '../../comun/pruebas/supabase-falso';
import { SupabaseService } from '../../supabase/supabase.service';
import { AlertasService } from './alertas.service';

// Fila con la forma en que la RPC obtener_notificaciones devuelve un aviso.
const AVISO = {
  id: 12,
  usuario_id: 'u-alm',
  tipo: 'PRESTAMO_VENCIDO',
  titulo: 'Préstamo vencido',
  mensaje: 'Taladro TAL-001 con Juan Pérez Soto · 2 día(s) de retraso',
  referencia_tipo: 'prestamos',
  referencia_id: 40,
  fecha_aviso: '2026-12-02',
  leida_en: null,
  creado_en: '2026-12-02T15:30:00.000Z',
};

// La RPC tiene su propia respuesta y las tablas se consumen en orden (primero el
// update y luego el conteo de no leídas).
function crear(rpc: RespuestaFalsa = { data: [], error: null }, tablas: RespuestaFalsa[] = []) {
  const consultas = tablas.map((respuesta) => crearSupabaseFalso(respuesta).consulta);
  const from = jest.fn();
  consultas.forEach((consulta) => from.mockReturnValueOnce(consulta));
  const llamarRpc = jest.fn().mockResolvedValue(rpc);
  const clienteDeUsuario = jest.fn(() => ({ rpc: llamarRpc, from }));
  const supabase = { clienteDeUsuario } as unknown as SupabaseService;
  return {
    supabase,
    rpc: llamarRpc,
    from,
    consultas,
    clienteDeUsuario,
    servicio: new AlertasService(supabase),
  };
}

describe('AlertasService', () => {
  describe('listar', () => {
    it('llama a obtener_notificaciones con el token y devuelve los avisos con su conteo', async () => {
      const { servicio, rpc, clienteDeUsuario } = crear({ data: [AVISO], error: null });

      const resultado = await servicio.listar('token-usuario');

      expect(clienteDeUsuario).toHaveBeenCalledWith('token-usuario');
      expect(rpc).toHaveBeenCalledWith('obtener_notificaciones');
      expect(resultado).toEqual({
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
      });
    });

    it('sin avisos devuelve una lista vacía y cero no leídas', async () => {
      const { servicio } = crear({ data: null, error: null });

      expect(await servicio.listar('token')).toEqual({ notificaciones: [], noLeidas: 0 });
    });

    it('propaga un error de negocio de la RPC', async () => {
      const { servicio } = crear({ data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } });

      await expect(servicio.listar('token')).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
        message: 'No hay sesión.',
      });
    });

    it('un fallo inesperado no se convierte en error de negocio', async () => {
      const { servicio } = crear({ data: null, error: { message: 'connection refused' } });

      await expect(servicio.listar('token')).rejects.not.toBeInstanceOf(ErrorNegocio);
    });
  });

  describe('marcarLeidas', () => {
    it('marca un aviso del usuario y devuelve cuántas quedan sin leer', async () => {
      const { servicio, consultas, rpc } = crear({ data: [], error: null }, [
        { data: [{ id: 12 }], error: null },
        { data: null, error: null, count: 2 },
      ]);

      const resultado = await servicio.marcarLeidas('token-usuario', 'u-alm', 12);

      expect(rpc).not.toHaveBeenCalled();
      const [actualizacion, conteo] = consultas;
      expect(actualizacion.update).toHaveBeenCalledWith({ leida_en: expect.any(String) });
      expect(actualizacion.eq).toHaveBeenCalledWith('usuario_id', 'u-alm');
      expect(actualizacion.is).toHaveBeenCalledWith('leida_en', null);
      expect(actualizacion.eq).toHaveBeenCalledWith('id', 12);
      expect(actualizacion.select).toHaveBeenCalledWith('id');
      expect(conteo.select).toHaveBeenCalledWith('id', { count: 'exact', head: true });
      expect(conteo.eq).toHaveBeenCalledWith('usuario_id', 'u-alm');
      expect(conteo.is).toHaveBeenCalledWith('leida_en', null);
      expect(resultado).toEqual({ actualizadas: 1, noLeidas: 2 });
    });

    it('sin id marca todos los avisos no leídos del usuario', async () => {
      const { servicio, consultas } = crear({ data: [], error: null }, [
        { data: [{ id: 12 }, { id: 13 }], error: null },
        { data: null, error: null, count: 0 },
      ]);

      const resultado = await servicio.marcarLeidas('token-usuario', 'u-alm');

      expect(resultado).toEqual({ actualizadas: 2, noLeidas: 0 });
      const [actualizacion] = consultas;
      expect(actualizacion.eq).not.toHaveBeenCalledWith('id', expect.anything());
    });

    it('si el aviso no es del usuario no actualiza nada y responde cero', async () => {
      const { servicio, consultas } = crear({ data: [], error: null }, [
        { data: [], error: null },
        { data: null, error: null, count: 1 },
      ]);

      const resultado = await servicio.marcarLeidas('token-usuario', 'u-alm', 99);

      expect(resultado).toEqual({ actualizadas: 0, noLeidas: 1 });
      expect(consultas[0].eq).toHaveBeenCalledWith('id', 99);
    });

    it('propaga un error de negocio al actualizar', async () => {
      const { servicio } = crear({ data: [], error: null }, [
        { data: null, error: { message: 'SIN_PERMISO: Tu usuario no puede modificar avisos.' } },
      ]);

      await expect(servicio.marcarLeidas('token', 'u-alm', 12)).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
      });
    });

    it('un fallo inesperado al contar las restantes no se convierte en error de negocio', async () => {
      const { servicio } = crear({ data: [], error: null }, [
        { data: [{ id: 12 }], error: null },
        { data: null, error: { message: 'connection refused' } },
      ]);

      await expect(servicio.marcarLeidas('token', 'u-alm', 12)).rejects.not.toBeInstanceOf(
        ErrorNegocio,
      );
    });
  });
});
