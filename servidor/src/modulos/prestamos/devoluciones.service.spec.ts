import { ErrorNegocio } from '../../comun/errores/error-negocio';
import { FirmasService } from '../../comun/firmas/firmas.service';
import { SupabaseService } from '../../supabase/supabase.service';
import { Rol, UsuarioAutenticado } from '../../comun/tipos/usuario-autenticado';
import { CacheActivosService } from './cache-activos.service';
import { DevolucionesService } from './devoluciones.service';
import { RegistrarDevolucionDto } from './dto/registrar-devolucion.dto';

const USUARIO: UsuarioAutenticado = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  token: 'token-usuario',
};

const FIRMA = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB';

const DTO: RegistrarDevolucionDto = {
  condicion: 'BUEN_ESTADO',
  firmaEntrega: FIRMA,
  firmaRecibe: FIRMA,
};

const DEVOLUCION = {
  devolucion_id: 12,
  folio: 'DEV-2026-0001',
  dias_retraso: 2,
  estado_activo: 'DISPONIBLE',
  // PostgREST manda timestamptz con zona "+00:00".
  devuelto_en: '2026-11-25T16:30:00+00:00',
};

interface Respuesta {
  data: unknown;
  error: { message: string } | null;
}

function crear(opciones: { prestamo?: Respuesta; rpc?: Respuesta } = {}) {
  const prestamo = opciones.prestamo ?? {
    data: { campus_id: 2, estado: 'ACTIVO' },
    error: null,
  };
  const rpcResultado = opciones.rpc ?? { data: [DEVOLUCION], error: null };

  const maybeSingle = jest.fn().mockResolvedValue(prestamo);
  const eq = jest.fn(() => ({ maybeSingle }));
  const select = jest.fn(() => ({ eq }));
  const from = jest.fn(() => ({ select }));
  const rpc = jest.fn().mockResolvedValue(rpcResultado);
  const cliente = { from, rpc };

  const supabase = {
    clienteDeUsuario: jest.fn(() => cliente),
  } as unknown as SupabaseService;

  const subir = jest.fn((_: string, __: string, ___: number, tipo: string) =>
    Promise.resolve({ ruta: tipo === 'ENTREGA' ? '2/firma-entrega.png' : '2/firma-recibe.png' }),
  );
  const validar = jest.fn();
  const firmas = { subir, validar } as unknown as FirmasService;
  const cacheActivos = { invalidarCampus: jest.fn() } as unknown as CacheActivosService;

  return {
    servicio: new DevolucionesService(supabase, firmas, cacheActivos),
    supabase,
    from,
    rpc,
    subir,
    validar,
    cacheActivos,
  };
}

describe('DevolucionesService', () => {
  it('sube las firmas, llama a la RPC en buen estado y devuelve el folio DEV-', async () => {
    const { servicio, from, rpc, subir, validar, cacheActivos } = crear();

    const resultado = await servicio.registrar(USUARIO, 40, DTO);

    expect(from).toHaveBeenCalledWith('vista_seguimiento_prestamos');
    expect(validar).toHaveBeenNthCalledWith(1, DTO.firmaEntrega);
    expect(validar).toHaveBeenNthCalledWith(2, DTO.firmaRecibe);
    expect(subir).toHaveBeenNthCalledWith(1, 'token-usuario', DTO.firmaEntrega, 2, 'ENTREGA');
    expect(subir).toHaveBeenNthCalledWith(2, 'token-usuario', DTO.firmaRecibe, 2, 'RECIBE');
    expect(rpc).toHaveBeenCalledWith('registrar_devolucion', {
      p_prestamo_id: 40,
      p_condicion: 'BUEN_ESTADO',
      p_descripcion_dano: undefined,
      p_observaciones: undefined,
      p_firma_entrega: '2/firma-entrega.png',
      p_firma_recibe: '2/firma-recibe.png',
    });
    expect(cacheActivos.invalidarCampus).toHaveBeenCalledWith(2, 1);
    expect(resultado).toEqual({
      devolucionId: 12,
      folio: 'DEV-2026-0001',
      diasRetraso: 2,
      estadoActivo: 'DISPONIBLE',
      devueltoEn: '2026-11-25T16:30:00.000Z',
    });
  });

  it('no manda fecha a la RPC y devuelve la fecha y hora que registró la base (HU9 E1)', async () => {
    const { servicio, rpc } = crear({
      rpc: {
        data: [{ ...DEVOLUCION, devuelto_en: '2026-11-24T20:15:00+00:00' }],
        error: null,
      },
    });

    const resultado = await servicio.registrar(USUARIO, 40, DTO);

    const parametros = (rpc.mock.calls[0] as unknown[])[1] as Record<string, unknown>;
    expect(parametros).not.toHaveProperty('p_devuelto_en');
    expect(resultado.devueltoEn).toBe('2026-11-24T20:15:00.000Z');
  });

  it('manda la descripción del daño y devuelve el activo en reparación', async () => {
    const { servicio, rpc } = crear({
      rpc: { data: [{ ...DEVOLUCION, estado_activo: 'EN_REPARACION' }], error: null },
    });
    const danado: RegistrarDevolucionDto = {
      ...DTO,
      condicion: 'DANADO',
      descripcionDano: 'Broca trabada',
    };

    const resultado = await servicio.registrar(USUARIO, 40, danado);

    expect(rpc).toHaveBeenCalledWith(
      'registrar_devolucion',
      expect.objectContaining({
        p_condicion: 'DANADO',
        p_descripcion_dano: 'Broca trabada',
      }),
    );
    expect(resultado.estadoActivo).toBe('EN_REPARACION');
  });

  it('responde PRESTAMO_NO_EXISTE y no sube firmas si la RLS no devuelve el préstamo', async () => {
    const { servicio, subir, rpc } = crear({ prestamo: { data: null, error: null } });

    await expect(servicio.registrar(USUARIO, 999, DTO)).rejects.toMatchObject({
      codigo: 'PRESTAMO_NO_EXISTE',
      message: 'El préstamo 999 no existe.',
    });
    expect(subir).not.toHaveBeenCalled();
    expect(rpc).not.toHaveBeenCalled();
  });

  it('responde PRESTAMO_CERRADO antes de subir firmas si el préstamo ya no está activo', async () => {
    const { servicio, subir, rpc } = crear({
      prestamo: { data: { campus_id: 2, estado: 'DEVUELTO' }, error: null },
    });

    await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
      codigo: 'PRESTAMO_CERRADO',
    });
    expect(subir).not.toHaveBeenCalled();
    expect(rpc).not.toHaveBeenCalled();
  });

  it('no sube firmas si falta la descripción de un activo dañado', async () => {
    const { servicio, subir, rpc } = crear();

    await expect(
      servicio.registrar(USUARIO, 40, {
        ...DTO,
        condicion: 'DANADO',
        descripcionDano: '   ',
      }),
    ).rejects.toMatchObject({ codigo: 'DESCRIPCION_REQUERIDA' });
    expect(subir).not.toHaveBeenCalled();
    expect(rpc).not.toHaveBeenCalled();
  });

  it('valida las dos firmas antes de subir para no dejar archivos huérfanos', async () => {
    const { servicio, validar, subir, rpc } = crear();
    validar.mockImplementationOnce(() => {
      throw Object.assign(new Error('firma inválida'), { codigo: 'FIRMA_INVALIDA' });
    });

    await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
      codigo: 'FIRMA_INVALIDA',
    });
    expect(subir).not.toHaveBeenCalled();
    expect(rpc).not.toHaveBeenCalled();
  });

  it('propaga FIRMA_INVALIDA y no llama a la RPC si una firma no es válida', async () => {
    const { servicio, subir, rpc } = crear();
    subir.mockImplementationOnce(() =>
      Promise.reject(Object.assign(new Error('firma inválida'), { codigo: 'FIRMA_INVALIDA' })),
    );

    await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
      codigo: 'FIRMA_INVALIDA',
    });
    expect(rpc).not.toHaveBeenCalled();
  });

  it('traduce los errores de negocio de la RPC y no invalida la caché', async () => {
    const { servicio, cacheActivos } = crear({
      rpc: {
        data: null,
        error: { message: 'PRESTAMO_CERRADO: El préstamo ya está cerrado (devuelto).' },
      },
    });

    await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
      codigo: 'PRESTAMO_CERRADO',
      message: 'El préstamo ya está cerrado (devuelto).',
      estadoHttp: 409,
    });
    expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
  });

  it('normaliza los números que devuelve PostgREST', async () => {
    const { servicio } = crear({
      rpc: {
        data: [
          {
            devolucion_id: '12',
            folio: 'DEV-2026-0001',
            dias_retraso: '0',
            estado_activo: 'DISPONIBLE',
            devuelto_en: '2026-11-25T16:30:00+00:00',
          },
        ],
        error: null,
      },
    });

    const resultado = await servicio.registrar(USUARIO, 40, DTO);

    expect(resultado.devolucionId).toBe(12);
    expect(resultado.diasRetraso).toBe(0);
  });

  // AI-100: escenarios de la HU9 que faltaban y la invalidación de la caché de activos.
  describe('escenarios de la HU9 y caché de activos (AI-100)', () => {
    it('devolución tardía: devuelve los días de retraso que calculó la base (HU9 E3)', async () => {
      const { servicio, cacheActivos } = crear({
        rpc: { data: [{ ...DEVOLUCION, dias_retraso: 5 }], error: null },
      });

      const resultado = await servicio.registrar(USUARIO, 40, DTO);

      expect(resultado.diasRetraso).toBe(5);
      expect(resultado.estadoActivo).toBe('DISPONIBLE');
      expect(cacheActivos.invalidarCampus).toHaveBeenCalledTimes(1);
      expect(cacheActivos.invalidarCampus).toHaveBeenCalledWith(2, 1);
    });

    it('dañado y con retraso: deja el activo en reparación e invalida la caché', async () => {
      const { servicio, cacheActivos } = crear({
        rpc: {
          data: [{ ...DEVOLUCION, dias_retraso: 1, estado_activo: 'EN_REPARACION' }],
          error: null,
        },
      });

      const resultado = await servicio.registrar(USUARIO, 40, {
        ...DTO,
        condicion: 'DANADO',
        descripcionDano: 'Cable pelado',
      });

      expect(resultado).toMatchObject({ diasRetraso: 1, estadoActivo: 'EN_REPARACION' });
      expect(cacheActivos.invalidarCampus).toHaveBeenCalledWith(2, 1);
    });

    it('invalida la caché solo después de que la RPC registró la devolución', async () => {
      const { servicio, rpc, cacheActivos } = crear();
      const invalidar = cacheActivos.invalidarCampus as jest.Mock;

      await servicio.registrar(USUARIO, 40, DTO);

      expect(invalidar.mock.invocationCallOrder[0]).toBeGreaterThan(
        rpc.mock.invocationCallOrder[0],
      );
    });

    it('si falla la subida de una firma no llama a la RPC ni invalida la caché', async () => {
      const { servicio, subir, rpc, cacheActivos } = crear();
      subir.mockImplementation((_: string, __: string, ___: number, tipo: string) =>
        tipo === 'RECIBE'
          ? Promise.reject(new ErrorNegocio('FIRMA_NO_SUBIDA', 'Storage no respondió.'))
          : Promise.resolve({ ruta: '2/firma-entrega.png' }),
      );

      await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
        codigo: 'FIRMA_NO_SUBIDA',
        message: 'Storage no respondió.',
      });
      expect(subir).toHaveBeenCalledTimes(2);
      expect(rpc).not.toHaveBeenCalled();
      expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
    });

    it('responde PRESTAMO_CERRADO si el préstamo ya se reportó como robo o extravío', async () => {
      const { servicio, subir, rpc, cacheActivos } = crear({
        prestamo: { data: { campus_id: 2, estado: 'ROBO_EXTRAVIO' }, error: null },
      });

      await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
        codigo: 'PRESTAMO_CERRADO',
        message: 'El préstamo 40 ya está cerrado (robo_extravio).',
        estadoHttp: 409,
      });
      expect(subir).not.toHaveBeenCalled();
      expect(rpc).not.toHaveBeenCalled();
      expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
    });

    it('no invalida la caché si el préstamo no existe, está cerrado o falta la descripción', async () => {
      const noExiste = crear({ prestamo: { data: null, error: null } });
      await expect(noExiste.servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
        codigo: 'PRESTAMO_NO_EXISTE',
      });
      expect(noExiste.cacheActivos.invalidarCampus).not.toHaveBeenCalled();

      const cerrado = crear({
        prestamo: { data: { campus_id: 2, estado: 'DEVUELTO' }, error: null },
      });
      await expect(cerrado.servicio.registrar(USUARIO, 40, DTO)).rejects.toMatchObject({
        codigo: 'PRESTAMO_CERRADO',
      });
      expect(cerrado.cacheActivos.invalidarCampus).not.toHaveBeenCalled();

      const sinDescripcion = crear();
      await expect(
        sinDescripcion.servicio.registrar(USUARIO, 40, { ...DTO, condicion: 'DANADO' }),
      ).rejects.toMatchObject({ codigo: 'DESCRIPCION_REQUERIDA', estadoHttp: 422 });
      expect(sinDescripcion.cacheActivos.invalidarCampus).not.toHaveBeenCalled();
    });

    it('propaga un error al leer el préstamo sin subir firmas ni llamar a la RPC', async () => {
      const { servicio, subir, rpc, cacheActivos } = crear({
        prestamo: { data: null, error: { message: 'fallo de conexión' } },
      });

      await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toThrow('fallo de conexión');
      expect(subir).not.toHaveBeenCalled();
      expect(rpc).not.toHaveBeenCalled();
      expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
    });

    it('falla si la base no devuelve la devolución registrada y no invalida la caché', async () => {
      const { servicio, cacheActivos } = crear({ rpc: { data: [], error: null } });

      await expect(servicio.registrar(USUARIO, 40, DTO)).rejects.toThrow(
        'La base no devolvió la devolución registrada.',
      );
      expect(cacheActivos.invalidarCampus).not.toHaveBeenCalled();
    });
  });
});
