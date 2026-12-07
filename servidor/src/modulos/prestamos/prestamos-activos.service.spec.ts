import { SupabaseService } from '../../supabase/supabase.service';
import { PrestamosService } from './prestamos.service';

interface Respuesta {
  data: unknown;
  error: { message: string } | null;
}

// Fila con la forma en que la RPC buscar_prestamos devuelve un préstamo activo.
const FILA_ACTIVO = {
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
  total_resultados: 1,
};

// Préstamo activo que todavía no vence: trae días restantes y no días de retraso.
const FILA_VIGENTE = {
  ...FILA_ACTIVO,
  prestamo_id: 41,
  folio: 'PRE-2026-0041',
  codigo: 'MUL-002',
  herramienta: 'Multímetro digital',
  modelo: 'UT61E',
  numero_serie: 'SN-MUL-002',
  trabajador_id: null,
  custodio: 'María López Ruiz',
  prestado_en: '2026-12-01T16:00:00.000Z',
  fecha_prevista: '2026-12-08T16:00:00.000Z',
  seguimiento: 'VIGENTE',
  dias_restantes: 4,
  dias_retraso: null,
};

// Seguimientos que buscar_prestamos traduce a estado ACTIVO.
const SEGUIMIENTOS_ACTIVOS = ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'];

// Cliente de Supabase simulado: cada llamada a la RPC consume una respuesta.
function crear(respuestasRpc: Respuesta[]) {
  const rpc = jest.fn();
  respuestasRpc.forEach((r) => rpc.mockResolvedValueOnce(r));
  const from = jest.fn();
  const clienteDeUsuario = jest.fn(() => ({ rpc, from }));
  const supabase = { clienteDeUsuario } as unknown as SupabaseService;
  return { servicio: new PrestamosService(supabase), rpc, from, clienteDeUsuario };
}

// HU9 · GET /prestamos/activos?q=
describe('PrestamosService', () => {
  describe('activos', () => {
    it('busca por código del activo solo entre los préstamos activos', async () => {
      const { servicio, rpc, clienteDeUsuario } = crear([{ data: [FILA_ACTIVO], error: null }]);

      const resultado = await servicio.activos('token-usuario', { q: 'TAL-001' });

      expect(clienteDeUsuario).toHaveBeenCalledWith('token-usuario');
      expect(rpc).toHaveBeenCalledTimes(1);
      expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: SEGUIMIENTOS_ACTIVOS,
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
        p_texto: 'TAL-001',
      });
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
        total: 1,
        pagina: 1,
        porPagina: 8,
      });
    });

    it('busca por solicitante y devuelve custodio, fechas y días de cada préstamo', async () => {
      const filas = [
        { ...FILA_VIGENTE, custodio: 'Juan Pérez Soto', total_resultados: 2 },
        { ...FILA_ACTIVO, total_resultados: 2 },
      ];
      const { servicio, rpc } = crear([{ data: filas, error: null }]);

      const resultado = await servicio.activos('token', { q: 'perez' });

      expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: SEGUIMIENTOS_ACTIVOS,
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
        p_texto: 'perez',
      });
      expect(resultado.total).toBe(2);
      expect(resultado.datos).toEqual([
        expect.objectContaining({
          id: 41,
          trabajadorId: null,
          custodio: 'Juan Pérez Soto',
          herramienta: 'Multímetro digital',
          prestadoEn: '2026-12-01T16:00:00.000Z',
          fechaPrevista: '2026-12-08T16:00:00.000Z',
          seguimiento: 'VIGENTE',
          diasRestantes: 4,
          diasRetraso: null,
        }),
        expect.objectContaining({
          id: 40,
          custodio: 'Juan Pérez Soto',
          herramienta: 'Taladro inalámbrico',
          seguimiento: 'VENCIDO',
          diasRestantes: null,
          diasRetraso: 2,
        }),
      ]);
    });

    it('sin texto lista todos los activos y no manda p_texto', async () => {
      const { servicio, rpc } = crear([{ data: [FILA_ACTIVO], error: null }]);

      await servicio.activos('token', {});

      expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: SEGUIMIENTOS_ACTIVOS,
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
      });
    });

    it('pagina con pagina y porPagina', async () => {
      const { servicio, rpc } = crear([{ data: [FILA_ACTIVO], error: null }]);

      const resultado = await servicio.activos('token', { q: 'taladro', pagina: 3, porPagina: 20 });

      expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: SEGUIMIENTOS_ACTIVOS,
        p_trabajador_id: undefined,
        p_limite: 20,
        p_desplazar: 40,
        p_texto: 'taladro',
      });
      expect(resultado).toMatchObject({ pagina: 3, porPagina: 20 });
    });

    it('normaliza los números que PostgREST puede devolver como texto', async () => {
      const fila = {
        ...FILA_ACTIVO,
        prestamo_id: '40',
        trabajador_id: '15',
        total_resultados: '1',
      };
      const { servicio } = crear([{ data: [fila], error: null }]);

      const resultado = await servicio.activos('token', {});

      expect(resultado.datos[0]).toMatchObject({ id: 40, trabajadorId: 15 });
      expect(resultado.total).toBe(1);
    });

    it('sin coincidencias responde datos vacíos y total 0 sin una segunda consulta', async () => {
      const { servicio, rpc } = crear([{ data: null, error: null }]);

      expect(await servicio.activos('token', { q: 'inexistente' })).toEqual({
        datos: [],
        total: 0,
        pagina: 1,
        porPagina: 8,
      });
      expect(rpc).toHaveBeenCalledTimes(1);
    });

    it('en una página fuera de rango recupera el total con una sonda al inicio', async () => {
      const { servicio, rpc } = crear([
        { data: [], error: null },
        { data: [{ ...FILA_ACTIVO, total_resultados: 5 }], error: null },
      ]);

      const resultado = await servicio.activos('token', { q: 'perez', pagina: 4 });

      expect(resultado).toEqual({ datos: [], total: 5, pagina: 4, porPagina: 8 });
      expect(rpc).toHaveBeenNthCalledWith(2, 'buscar_prestamos', {
        p_seguimientos: SEGUIMIENTOS_ACTIVOS,
        p_trabajador_id: undefined,
        p_limite: 1,
        p_desplazar: 0,
        p_texto: 'perez',
      });
    });

    it('no consulta tablas directamente: todo pasa por buscar_prestamos', async () => {
      const { servicio, from } = crear([{ data: [FILA_ACTIVO], error: null }]);

      await servicio.activos('token', { q: 'TAL-001' });

      expect(from).not.toHaveBeenCalled();
    });

    it('propaga el error de la base como error de negocio', async () => {
      const { servicio } = crear([
        { data: null, error: { message: 'SIN_PERMISO: La cuenta no está activa.' } },
      ]);

      await expect(servicio.activos('token', {})).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
      });
    });

    it('propaga un error desconocido tal cual', async () => {
      const { servicio } = crear([{ data: null, error: { message: 'fallo de red' } }]);

      await expect(servicio.activos('token', {})).rejects.toThrow('fallo de red');
    });
  });
});
