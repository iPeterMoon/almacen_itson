import { SupabaseService } from '../../supabase/supabase.service';
import { PrestamosService } from './prestamos.service';

// Fila con la forma en que la RPC buscar_prestamos devuelve un préstamo.
const FILA = {
  prestamo_id: 40,
  folio: 'PRE-2026-0040',
  codigo: 'TAL-001',
  herramienta: 'Taladro inalámbrico',
  modelo: 'DCD771',
  numero_serie: 'SN-TAL-001',
  trabajador_id: 15,
  custodio: 'Juan Pérez Soto',
  prestado_en: '2026-11-25T16:00:00.000Z',
  fecha_prevista: '2026-11-30T16:00:00.000Z',
  devuelto_en: null,
  seguimiento: 'VENCIDO',
  dias_restantes: null,
  dias_retraso: 2,
  condicion: null,
  total_resultados: 3,
};

// Una fila de conteo con el total indicado (solo importa total_resultados).
const conteo = (total: number) => ({
  data: total > 0 ? [{ ...FILA, total_resultados: total }] : [],
  error: null,
});

// La primera llamada a la RPC es la página; las siguientes, los conteos de
// VIGENTE, PROXIMO_A_VENCER y VENCIDO en ese orden.
function crear(
  respuestas: { data: unknown; error: { message: string } | null }[] = [
    { data: [FILA], error: null },
    conteo(5),
    conteo(1),
    conteo(3),
  ],
) {
  const rpc = jest.fn();
  respuestas.forEach((r) => rpc.mockResolvedValueOnce(r));
  const clienteDeUsuario = jest.fn(() => ({ rpc }));
  const supabase = { clienteDeUsuario } as unknown as SupabaseService;
  return { rpc, clienteDeUsuario, servicio: new PrestamosService(supabase) };
}

describe('PrestamosService', () => {
  describe('panel', () => {
    it('devuelve la página en camelCase con el total y los conteos por estado', async () => {
      const { servicio, clienteDeUsuario } = crear();

      const resultado = await servicio.panel('token-usuario', {});

      expect(clienteDeUsuario).toHaveBeenCalledWith('token-usuario');
      expect(resultado).toEqual({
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
        total: 9,
        pagina: 1,
        porPagina: 8,
        conteos: { VIGENTE: 5, PROXIMO_A_VENCER: 1, VENCIDO: 3 },
      });
    });

    it('sin estado pide los tres seguimientos activos, sin texto, en la primera página', async () => {
      const { servicio, rpc } = crear();

      await servicio.panel('token', {});

      expect(rpc).toHaveBeenNthCalledWith(1, 'buscar_prestamos', {
        p_seguimientos: ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'],
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
      });
    });

    it('filtra por estado y custodio, pagina y cuenta cada estado con el mismo custodio', async () => {
      const { servicio, rpc } = crear();

      const resultado = await servicio.panel('token', {
        estado: 'VENCIDO',
        trabajadorId: 15,
        pagina: 3,
        porPagina: 20,
      });

      expect(rpc).toHaveBeenCalledTimes(4);
      expect(rpc).toHaveBeenNthCalledWith(1, 'buscar_prestamos', {
        p_seguimientos: ['VENCIDO'],
        p_trabajador_id: 15,
        p_limite: 20,
        p_desplazar: 40,
      });
      ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'].forEach((s, i) =>
        expect(rpc).toHaveBeenNthCalledWith(i + 2, 'buscar_prestamos', {
          p_seguimientos: [s],
          p_trabajador_id: 15,
          p_limite: 1,
          p_desplazar: 0,
        }),
      );
      // El total es el del estado filtrado; los conteos siguen trayendo los tres.
      expect(resultado.total).toBe(3);
      expect(resultado.conteos).toEqual({ VIGENTE: 5, PROXIMO_A_VENCER: 1, VENCIDO: 3 });
      expect(resultado).toMatchObject({ pagina: 3, porPagina: 20 });
    });

    it('con q busca el texto en la página y en los conteos de cada estado', async () => {
      const { servicio, rpc } = crear();

      await servicio.panel('token', { q: 'taladro' });

      expect(rpc).toHaveBeenCalledTimes(4);
      expect(rpc).toHaveBeenNthCalledWith(1, 'buscar_prestamos', {
        p_seguimientos: ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'],
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
        p_texto: 'taladro',
      });
      ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'].forEach((s, i) =>
        expect(rpc).toHaveBeenNthCalledWith(i + 2, 'buscar_prestamos', {
          p_seguimientos: [s],
          p_trabajador_id: undefined,
          p_limite: 1,
          p_desplazar: 0,
          p_texto: 'taladro',
        }),
      );
    });

    it('una página fuera de rango responde sin filas pero con el total real', async () => {
      const { servicio } = crear([{ data: [], error: null }, conteo(5), conteo(1), conteo(3)]);

      const resultado = await servicio.panel('token', { pagina: 99 });

      expect(resultado.datos).toEqual([]);
      expect(resultado.total).toBe(9);
    });

    it('sin préstamos responde datos vacíos, total 0 y conteos en 0', async () => {
      const vacio = { data: null, error: null };
      const { servicio } = crear([vacio, vacio, vacio, vacio]);

      expect(await servicio.panel('token', {})).toEqual({
        datos: [],
        total: 0,
        pagina: 1,
        porPagina: 8,
        conteos: { VIGENTE: 0, PROXIMO_A_VENCER: 0, VENCIDO: 0 },
      });
    });

    it('propaga un error de negocio de la RPC', async () => {
      const error = { data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } };
      const { servicio } = crear([error, error, error, error]);

      await expect(servicio.panel('token', {})).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
        message: 'No hay sesión.',
      });
    });

    it('un error inesperado de la base se propaga como error genérico', async () => {
      const error = { data: null, error: { message: 'connection reset' } };
      const { servicio } = crear([error, conteo(0), conteo(0), conteo(0)]);

      await expect(servicio.panel('token', {})).rejects.toThrow('connection reset');
    });

    it('un error en uno de los conteos también hace fallar el panel', async () => {
      const { servicio } = crear([
        { data: [FILA], error: null },
        conteo(5),
        { data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } },
        conteo(3),
      ]);

      await expect(servicio.panel('token', {})).rejects.toMatchObject({ codigo: 'SIN_PERMISO' });
    });

    it('un préstamo sin trabajador ni días calculados responde null en esos campos', async () => {
      const sinTrabajador = {
        ...FILA,
        trabajador_id: null,
        dias_restantes: undefined,
        dias_retraso: undefined,
      };
      const { servicio } = crear([
        { data: [sinTrabajador], error: null },
        conteo(0),
        conteo(0),
        conteo(1),
      ]);

      const [prestamo] = (await servicio.panel('token', {})).datos;

      expect(prestamo).toMatchObject({
        trabajadorId: null,
        diasRestantes: null,
        diasRetraso: null,
      });
    });

    it('convierte a número los identificadores y totales que llegan como texto', async () => {
      const comoTexto = { ...FILA, prestamo_id: '40', trabajador_id: '15' };
      const { servicio } = crear([
        { data: [comoTexto], error: null },
        { data: [{ ...FILA, total_resultados: '5' }], error: null },
        conteo(0),
        conteo(0),
      ]);

      const resultado = await servicio.panel('token', { estado: 'VIGENTE' });

      expect(resultado.datos[0]).toMatchObject({ id: 40, trabajadorId: 15 });
      expect(resultado.conteos.VIGENTE).toBe(5);
      expect(resultado.total).toBe(5);
    });
  });
});
