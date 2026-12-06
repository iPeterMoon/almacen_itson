import { Rol, UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { SupabaseService } from '../../supabase/supabase.service';
import { CacheActivosService } from './cache-activos.service';
import { RoboExtravioService } from './robo-extravio.service';

const USUARIO: UsuarioAutenticado = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  token: 'token-usuario',
};

const DTO = { declaracion: 'Me robaron el taladro del carro.' };

interface Respuesta {
  data: unknown;
  error: { message: string } | null;
}

function crear(opciones: { prestamo?: Respuesta; rpc?: Respuesta } = {}) {
  const prestamo = opciones.prestamo ?? { data: { campus_id: 2 }, error: null };
  const rpcResultado = opciones.rpc ?? { data: 'ROB-2026-0001', error: null };

  const maybeSingle = jest.fn().mockResolvedValue(prestamo);
  const eq = jest.fn(() => ({ maybeSingle }));
  const select = jest.fn(() => ({ eq }));
  const from = jest.fn(() => ({ select }));
  const rpc = jest.fn().mockResolvedValue(rpcResultado);
  const cliente = { from, rpc };

  const supabase = {
    clienteDeUsuario: jest.fn(() => cliente),
  } as unknown as SupabaseService;
  const cacheActivos = { invalidarCampus: jest.fn() } as unknown as CacheActivosService;

  return {
    servicio: new RoboExtravioService(supabase, cacheActivos),
    supabase,
    from,
    select,
    eq,
    rpc,
    cacheActivos,
  };
}

describe('RoboExtravioService', () => {
  it('llama a la RPC con la declaración, invalida la caché y devuelve el folio ROB-', async () => {
    const { servicio, supabase, from, select, eq, rpc, cacheActivos } = crear();

    const resultado = await servicio.reportar(USUARIO, 40, DTO);

    expect(supabase.clienteDeUsuario).toHaveBeenCalledWith('token-usuario');
    expect(from).toHaveBeenCalledWith('vista_seguimiento_prestamos');
    expect(select).toHaveBeenCalledWith('campus_id');
    expect(eq).toHaveBeenCalledWith('prestamo_id', 40);
    expect(rpc).toHaveBeenCalledWith('reportar_robo_extravio', {
      p_prestamo_id: 40,
      p_declaracion: 'Me robaron el taladro del carro.',
    });
    // Campus del préstamo y del usuario.
    expect(cacheActivos.invalidarCampus).toHaveBeenCalledWith(2, 1);
    expect(resultado).toEqual({ folio: 'ROB-2026-0001' });
  });

  it('manda a la RPC el tipo, la fecha, la hora y el lugar del incidente (AI-103)', async () => {
    const { servicio, rpc } = crear();

    await servicio.reportar(USUARIO, 40, {
      ...DTO,
      tipo: 'ROBO',
      fechaIncidente: '2026-11-24',
      horaIncidente: '14:30',
      lugar: 'Estacionamiento norte',
    });

    expect(rpc).toHaveBeenCalledWith('reportar_robo_extravio', {
      p_prestamo_id: 40,
      p_declaracion: 'Me robaron el taladro del carro.',
      p_tipo: 'ROBO',
      p_fecha_incidente: '2026-11-24',
      p_hora_incidente: '14:30',
      p_lugar: 'Estacionamiento norte',
    });
  });

  it('sin datos del incidente no manda esos parámetros', async () => {
    const { servicio, rpc } = crear();

    await servicio.reportar(USUARIO, 40, DTO);

    const parametros = (rpc.mock.calls[0] as unknown[])[1] as Record<string, unknown>;
    expect(Object.keys(parametros).sort()).toEqual(['p_declaracion', 'p_prestamo_id']);
  });

  it('traduce FECHA_INCIDENTE_INVALIDA de la RPC a 422', async () => {
    const { servicio } = crear({
      rpc: {
        data: null,
        error: {
          message: 'FECHA_INCIDENTE_INVALIDA: La fecha del incidente no puede ser futura.',
        },
      },
    });

    await expect(
      servicio.reportar(USUARIO, 40, { ...DTO, fechaIncidente: '2030-01-01' }),
    ).rejects.toMatchObject({
      codigo: 'FECHA_INCIDENTE_INVALIDA',
      estadoHttp: 422,
      message: 'La fecha del incidente no puede ser futura.',
    });
  });

  it('normaliza el campus que devuelve PostgREST como texto', async () => {
    const { servicio, cacheActivos } = crear({
      prestamo: { data: { campus_id: '2' }, error: null },
    });

    await servicio.reportar(USUARIO, 40, DTO);

    expect(cacheActivos.invalidarCampus).toHaveBeenCalledWith(2, 1);
  });

  it('responde PRESTAMO_NO_EXISTE y no llama a la RPC si la RLS no devuelve el préstamo', async () => {
    const { servicio, rpc, cacheActivos } = crear({ prestamo: { data: null, error: null } });

    await expect(servicio.reportar(USUARIO, 999, DTO)).rejects.toMatchObject({
      codigo: 'PRESTAMO_NO_EXISTE',
      message: 'El préstamo 999 no existe.',
      estadoHttp: 404,
    });
    expect(rpc).not.toHaveBeenCalled();
    expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
  });

  it('propaga un error al leer el préstamo sin llamar a la RPC', async () => {
    const { servicio, rpc } = crear({
      prestamo: { data: null, error: { message: 'fallo de conexión' } },
    });

    await expect(servicio.reportar(USUARIO, 40, DTO)).rejects.toThrow('fallo de conexión');
    expect(rpc).not.toHaveBeenCalled();
  });

  it.each([
    ['PRESTAMO_CERRADO', 'El préstamo ya está cerrado (devuelto).', 409],
    ['PRESTAMO_CERRADO', 'El préstamo ya está cerrado (robo_extravio).', 409],
    ['CAMPUS_DISTINTO', 'El activo es de otro campus.', 403],
    ['DECLARACION_REQUERIDA', 'Captura la declaración del trabajador.', 422],
  ])(
    'traduce %s de la RPC y no invalida la caché',
    async (codigo: string, mensaje: string, estadoHttp: number) => {
      const { servicio, cacheActivos } = crear({
        rpc: { data: null, error: { message: `${codigo}: ${mensaje}` } },
      });

      await expect(servicio.reportar(USUARIO, 40, DTO)).rejects.toMatchObject({
        codigo,
        message: mensaje,
        estadoHttp,
      });
      expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
    },
  );

  it('responde el mismo mensaje con id si la RPC dice que el préstamo no existe', async () => {
    // El préstamo dejó de ser visible entre la consulta y la RPC.
    const { servicio, cacheActivos } = crear({
      rpc: { data: null, error: { message: 'PRESTAMO_NO_EXISTE: El préstamo no existe.' } },
    });

    await expect(servicio.reportar(USUARIO, 40, DTO)).rejects.toMatchObject({
      codigo: 'PRESTAMO_NO_EXISTE',
      message: 'El préstamo 40 no existe.',
      estadoHttp: 404,
    });
    expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
  });

  it('propaga un error de la RPC que no es de negocio', async () => {
    const { servicio, cacheActivos } = crear({
      rpc: { data: null, error: { message: 'permission denied for function' } },
    });

    await expect(servicio.reportar(USUARIO, 40, DTO)).rejects.toThrow(
      'permission denied for function',
    );
    expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
  });

  it('falla si la base no devuelve el folio', async () => {
    const { servicio, cacheActivos } = crear({ rpc: { data: null, error: null } });

    await expect(servicio.reportar(USUARIO, 40, DTO)).rejects.toThrow(
      'La base no devolvió el folio del reporte.',
    );
    expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
  });
});
