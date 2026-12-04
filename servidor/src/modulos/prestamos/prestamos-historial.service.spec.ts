import { SupabaseService } from '../../supabase/supabase.service';
import { PrestamosService } from './prestamos.service';

interface Respuesta {
  data: unknown;
  error: { message: string } | null;
}

// Fila con la forma en que la RPC buscar_prestamos devuelve un préstamo.
const FILA_HISTORIAL = {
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
  total_resultados: 12,
};

// Fila con la forma en que vista_seguimiento_prestamos devuelve el detalle.
const FILA_DETALLE = {
  prestamo_id: 40,
  folio: 'PRE-2026-0040',
  boleta_folio: 'BOL-2026-0045',
  activo_id: 4,
  codigo: 'TAL-001',
  herramienta: 'Taladro inalámbrico',
  modelo: 'DCD771',
  numero_serie: 'SN-TAL-001',
  trabajador_id: 15,
  custodio: 'Juan Pérez Soto',
  numero_solicitud: 'SOL-2026-008',
  campus_id: 1,
  dias_prestamo: 3,
  prestado_en: '2026-11-20T10:00:00.000Z',
  fecha_prevista: '2026-11-23T10:00:00.000Z',
  estado: 'ACTIVO',
  seguimiento: 'VIGENTE',
  dias_restantes: 1,
  dias_retraso: null,
  devuelto_en: null,
  condicion: null,
};

const DEVOLUCION = {
  folio: 'DEV-2026-0010',
  devuelto_en: '2026-11-25T09:30:00.000Z',
  condicion: 'BUEN_ESTADO',
  descripcion_dano: null,
  observaciones: 'Se entregó con estuche',
  dias_retraso: 2,
};

const REPORTE = {
  folio: 'ROBO-2026-0003',
  declaracion: 'No se localizó el equipo en el almacén.',
  reportado_en: '2026-11-26T18:00:00.000Z',
};

type Tabla = 'vista_seguimiento_prestamos' | 'devoluciones' | 'reportes_robo_extravio';

// Cliente de Supabase simulado con respuestas por tabla y por RPC.
function crear(
  respuestas: Partial<Record<Tabla, Respuesta>> = {},
  respuestasRpc: Respuesta[] = [],
) {
  const rpc = jest.fn();
  respuestasRpc.forEach((r) => rpc.mockResolvedValueOnce(r));

  const consultas: { tabla: string; llamadas: unknown[][] }[] = [];
  const from = jest.fn((tabla: string) => {
    const registro = { tabla, llamadas: [] as unknown[][] };
    consultas.push(registro);
    const consulta: Record<string, unknown> = {};
    for (const metodo of ['select', 'eq', 'maybeSingle']) {
      consulta[metodo] = (...args: unknown[]) => {
        registro.llamadas.push([metodo, ...args]);
        return consulta;
      };
    }
    const respuesta = respuestas[tabla as Tabla] ?? {
      data: null,
      error: { message: `Tabla no simulada: ${tabla}` },
    };
    consulta.then = (
      resolver: (valor: Respuesta) => unknown,
      rechazar: (motivo: unknown) => unknown,
    ) => Promise.resolve(respuesta).then(resolver, rechazar);
    return consulta;
  });

  const clienteDeUsuario = jest.fn(() => ({ rpc, from }));
  const supabase = { clienteDeUsuario } as unknown as SupabaseService;
  return {
    servicio: new PrestamosService(supabase),
    rpc,
    from,
    consultas,
    clienteDeUsuario,
  };
}

describe('PrestamosService', () => {
  describe('historial', () => {
    it('devuelve la página en camelCase, con el cumplimiento y el total', async () => {
      const { servicio, clienteDeUsuario } = crear({}, [{ data: [FILA_HISTORIAL], error: null }]);

      const resultado = await servicio.historial('token-usuario', {});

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
      });
    });

    it('pide todos los seguimientos, sin custodio y con el texto en la primera página', async () => {
      const { servicio, rpc } = crear({}, [{ data: [FILA_HISTORIAL], error: null }]);

      await servicio.historial('token', { q: 'taladro' });

      expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
        p_texto: 'taladro',
      });
    });

    it('pagina y no manda texto cuando la búsqueda viene vacía', async () => {
      const { servicio, rpc } = crear({}, [{ data: [FILA_HISTORIAL], error: null }]);

      await servicio.historial('token', { pagina: 3, porPagina: 20 });

      expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 20,
        p_desplazar: 40,
      });
    });

    it('traduce devuelto a A_TIEMPO o CON_RETRASO y conserva robo/extravío', async () => {
      const filas = [
        {
          ...FILA_HISTORIAL,
          prestamo_id: 1,
          seguimiento: 'DEVUELTO',
          dias_retraso: 0,
          devuelto_en: '2026-11-30T16:00:00.000Z',
          condicion: 'BUEN_ESTADO',
          total_resultados: 3,
        },
        {
          ...FILA_HISTORIAL,
          prestamo_id: 2,
          seguimiento: 'DEVUELTO',
          dias_retraso: 2,
          devuelto_en: '2026-12-02T16:00:00.000Z',
          condicion: 'DANADO',
          total_resultados: 3,
        },
        {
          ...FILA_HISTORIAL,
          prestamo_id: 3,
          seguimiento: 'ROBO_EXTRAVIO',
          dias_retraso: null,
          total_resultados: 3,
        },
      ];
      const { servicio } = crear({}, [{ data: filas, error: null }]);

      const resultado = await servicio.historial('token', {});

      expect(resultado.datos.map((p) => p.cumplimiento)).toEqual([
        'A_TIEMPO',
        'CON_RETRASO',
        'ROBO_EXTRAVIO',
      ]);
      expect(resultado.datos[1]).toMatchObject({
        devueltoEn: '2026-12-02T16:00:00.000Z',
        condicion: 'DANADO',
      });
    });

    it('marca CON_RETRASO si la devolución fue el mismo día pero después de la hora', async () => {
      const fila = {
        ...FILA_HISTORIAL,
        seguimiento: 'DEVUELTO',
        fecha_prevista: '2026-11-30T10:00:00.000Z',
        devuelto_en: '2026-11-30T17:00:00.000Z',
        dias_retraso: 0,
        condicion: 'BUEN_ESTADO',
      };
      const { servicio } = crear({}, [{ data: [fila], error: null }]);

      const resultado = await servicio.historial('token', {});

      expect(resultado.datos[0].cumplimiento).toBe('CON_RETRASO');
      expect(resultado.datos[0].diasRetraso).toBe(0);
    });

    it('sin coincidencias responde datos vacíos y total 0', async () => {
      const { servicio } = crear({}, [{ data: null, error: null }]);

      expect(await servicio.historial('token', {})).toEqual({
        datos: [],
        total: 0,
        pagina: 1,
        porPagina: 8,
      });
    });

    it('en una página fuera de rango recupera el total con una sonda al inicio', async () => {
      const { servicio, rpc } = crear({}, [
        { data: [], error: null },
        { data: [{ ...FILA_HISTORIAL, total_resultados: 12 }], error: null },
      ]);

      const resultado = await servicio.historial('token', { pagina: 3 });

      expect(resultado).toEqual({
        datos: [],
        total: 12,
        pagina: 3,
        porPagina: 8,
      });
      expect(rpc).toHaveBeenNthCalledWith(2, 'buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 1,
        p_desplazar: 0,
      });
    });

    it('la sonda del total conserva el texto de búsqueda', async () => {
      const { servicio, rpc } = crear({}, [
        { data: [], error: null },
        { data: [{ ...FILA_HISTORIAL, total_resultados: 4 }], error: null },
      ]);

      await servicio.historial('token', { pagina: 2, q: 'taladro' });

      expect(rpc).toHaveBeenNthCalledWith(2, 'buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 1,
        p_desplazar: 0,
        p_texto: 'taladro',
      });
    });

    it('propaga un error de negocio de la RPC', async () => {
      const { servicio } = crear({}, [
        { data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } },
      ]);

      await expect(servicio.historial('token', {})).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
        message: 'No hay sesión.',
      });
    });

    it('un error inesperado de la base se propaga como error genérico', async () => {
      const { servicio } = crear({}, [{ data: null, error: { message: 'connection reset' } }]);

      await expect(servicio.historial('token', {})).rejects.toThrow('connection reset');
    });

    it('en la primera página sin filas no repite la consulta para el total', async () => {
      const { servicio, rpc } = crear({}, [{ data: [], error: null }]);

      expect((await servicio.historial('token', { q: 'nada' })).total).toBe(0);
      expect(rpc).toHaveBeenCalledTimes(1);
    });

    it('sin fecha de devolución decide el cumplimiento por los días de retraso', async () => {
      const devuelto = { ...FILA_HISTORIAL, seguimiento: 'DEVUELTO', devuelto_en: null };
      const { servicio } = crear({}, [
        {
          data: [
            { ...devuelto, dias_retraso: 3 },
            { ...devuelto, dias_retraso: 0 },
            { ...devuelto, dias_retraso: null },
          ],
          error: null,
        },
      ]);

      const resultado = await servicio.historial('token', {});

      expect(resultado.datos.map((p) => p.cumplimiento)).toEqual([
        'CON_RETRASO',
        'A_TIEMPO',
        'A_TIEMPO',
      ]);
    });

    it('con una fecha no válida también decide por los días de retraso', async () => {
      const { servicio } = crear({}, [
        {
          data: [
            {
              ...FILA_HISTORIAL,
              seguimiento: 'DEVUELTO',
              devuelto_en: 'no es fecha',
              dias_retraso: 1,
            },
          ],
          error: null,
        },
      ]);

      const [prestamo] = (await servicio.historial('token', {})).datos;

      expect(prestamo.cumplimiento).toBe('CON_RETRASO');
    });

    it('un préstamo devuelto antes de la fecha prevista queda A_TIEMPO con su condición', async () => {
      const { servicio } = crear({}, [
        {
          data: [
            {
              ...FILA_HISTORIAL,
              trabajador_id: null,
              seguimiento: 'DEVUELTO',
              devuelto_en: '2026-11-29T16:00:00.000Z',
              dias_retraso: 0,
              condicion: 'BUEN_ESTADO',
            },
          ],
          error: null,
        },
      ]);

      const [prestamo] = (await servicio.historial('token', {})).datos;

      expect(prestamo).toMatchObject({
        trabajadorId: null,
        devueltoEn: '2026-11-29T16:00:00.000Z',
        condicion: 'BUEN_ESTADO',
        cumplimiento: 'A_TIEMPO',
      });
    });
  });

  describe('obtener', () => {
    it('devuelve el detalle activo sin consultar devoluciones ni reportes', async () => {
      const { servicio, consultas } = crear({
        vista_seguimiento_prestamos: { data: FILA_DETALLE, error: null },
      });

      const resultado = await servicio.obtener('token', 40);

      expect(resultado).toEqual({
        id: 40,
        folio: 'PRE-2026-0040',
        boletaFolio: 'BOL-2026-0045',
        numeroSolicitud: 'SOL-2026-008',
        campusId: 1,
        estado: 'ACTIVO',
        seguimiento: 'VIGENTE',
        cumplimiento: 'VIGENTE',
        diasRestantes: 1,
        diasRetraso: null,
        activo: {
          id: 4,
          codigo: 'TAL-001',
          nombre: 'Taladro inalámbrico',
          modelo: 'DCD771',
          numeroSerie: 'SN-TAL-001',
        },
        solicitante: {
          trabajadorId: 15,
          nombre: 'Juan Pérez Soto',
        },
        prestadoEn: '2026-11-20T10:00:00.000Z',
        fechaPrevista: '2026-11-23T10:00:00.000Z',
        devueltoEn: null,
        diasPrestamo: 3,
        devolucion: null,
        reporteRobo: null,
      });
      expect(consultas.map((c) => c.tabla)).toEqual(['vista_seguimiento_prestamos']);
      expect(consultas[0].llamadas).toContainEqual(['eq', 'prestamo_id', 40]);
    });

    it('incluye la devolución cuando el préstamo está devuelto', async () => {
      const { servicio, consultas } = crear({
        vista_seguimiento_prestamos: {
          data: {
            ...FILA_DETALLE,
            estado: 'DEVUELTO',
            seguimiento: 'DEVUELTO',
            dias_restantes: null,
            dias_retraso: 2,
            devuelto_en: DEVOLUCION.devuelto_en,
            condicion: DEVOLUCION.condicion,
          },
          error: null,
        },
        devoluciones: { data: DEVOLUCION, error: null },
      });

      const resultado = await servicio.obtener('token', 40);

      expect(resultado).toMatchObject({
        estado: 'DEVUELTO',
        cumplimiento: 'CON_RETRASO',
        devueltoEn: DEVOLUCION.devuelto_en,
        devolucion: {
          folio: 'DEV-2026-0010',
          devueltoEn: DEVOLUCION.devuelto_en,
          condicion: 'BUEN_ESTADO',
          descripcionDano: null,
          observaciones: 'Se entregó con estuche',
          diasRetraso: 2,
        },
        reporteRobo: null,
      });
      expect(consultas.map((c) => c.tabla)).toEqual([
        'vista_seguimiento_prestamos',
        'devoluciones',
      ]);
      expect(consultas[1].llamadas).toContainEqual(['eq', 'prestamo_id', 40]);
    });

    it('marca CON_RETRASO si la devolución fue el mismo día pero después de la hora', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: {
          data: {
            ...FILA_DETALLE,
            estado: 'DEVUELTO',
            seguimiento: 'DEVUELTO',
            dias_restantes: null,
            dias_retraso: 0,
            fecha_prevista: '2026-11-23T10:00:00.000Z',
            devuelto_en: '2026-11-23T17:00:00.000Z',
            condicion: 'BUEN_ESTADO',
          },
          error: null,
        },
        devoluciones: {
          data: {
            ...DEVOLUCION,
            devuelto_en: '2026-11-23T17:00:00.000Z',
            dias_retraso: 0,
          },
          error: null,
        },
      });

      const resultado = await servicio.obtener('token', 40);

      expect(resultado.cumplimiento).toBe('CON_RETRASO');
      expect(resultado.diasRetraso).toBe(0);
    });

    it('incluye el reporte cuando el préstamo es robo o extravío', async () => {
      const { servicio, consultas } = crear({
        vista_seguimiento_prestamos: {
          data: {
            ...FILA_DETALLE,
            estado: 'ROBO_EXTRAVIO',
            seguimiento: 'ROBO_EXTRAVIO',
            dias_restantes: null,
            dias_retraso: null,
          },
          error: null,
        },
        reportes_robo_extravio: { data: REPORTE, error: null },
      });

      const resultado = await servicio.obtener('token', 40);

      expect(resultado).toMatchObject({
        estado: 'ROBO_EXTRAVIO',
        cumplimiento: 'ROBO_EXTRAVIO',
        devolucion: null,
        reporteRobo: {
          folio: 'ROBO-2026-0003',
          declaracion: 'No se localizó el equipo en el almacén.',
          reportadoEn: '2026-11-26T18:00:00.000Z',
        },
      });
      expect(consultas.map((c) => c.tabla)).toEqual([
        'vista_seguimiento_prestamos',
        'reportes_robo_extravio',
      ]);
    });

    it('responde PRESTAMO_NO_EXISTE cuando la vista no devuelve fila', async () => {
      const { servicio, consultas } = crear({
        vista_seguimiento_prestamos: { data: null, error: null },
      });

      await expect(servicio.obtener('token', 99)).rejects.toMatchObject({
        codigo: 'PRESTAMO_NO_EXISTE',
        estadoHttp: 404,
      });
      expect(consultas).toHaveLength(1);
    });

    it('propaga un error de negocio de la vista', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: {
          data: null,
          error: { message: 'SIN_PERMISO: No hay sesión.' },
        },
      });

      await expect(servicio.obtener('token', 40)).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
        message: 'No hay sesión.',
      });
    });

    it('un error inesperado de la base se propaga como error genérico', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: {
          data: null,
          error: { message: 'connection reset' },
        },
      });

      await expect(servicio.obtener('token', 40)).rejects.toThrow('connection reset');
    });

    const DEVUELTO = {
      ...FILA_DETALLE,
      estado: 'DEVUELTO',
      seguimiento: 'DEVUELTO',
      dias_restantes: null,
      dias_retraso: 0,
      devuelto_en: '2026-11-22T10:00:00.000Z',
      condicion: 'BUEN_ESTADO',
    };
    const ROBO = {
      ...FILA_DETALLE,
      estado: 'ROBO_EXTRAVIO',
      seguimiento: 'ROBO_EXTRAVIO',
      dias_restantes: null,
    };

    it('un préstamo devuelto antes de la fecha prevista queda A_TIEMPO', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: DEVUELTO, error: null },
        devoluciones: {
          data: { ...DEVOLUCION, devuelto_en: DEVUELTO.devuelto_en, dias_retraso: 0 },
          error: null,
        },
      });

      const resultado = await servicio.obtener('token', 40);

      expect(resultado.cumplimiento).toBe('A_TIEMPO');
      expect(resultado.devolucion?.diasRetraso).toBe(0);
    });

    it('si el préstamo devuelto no tiene registro de devolución responde devolucion null', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: DEVUELTO, error: null },
        devoluciones: { data: null, error: null },
      });

      expect((await servicio.obtener('token', 40)).devolucion).toBeNull();
    });

    it('si el robo no tiene reporte registrado responde reporteRobo null', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: ROBO, error: null },
        reportes_robo_extravio: { data: null, error: null },
      });

      expect((await servicio.obtener('token', 40)).reporteRobo).toBeNull();
    });

    it('propaga un error de negocio al consultar la devolución', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: DEVUELTO, error: null },
        devoluciones: { data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } },
      });

      await expect(servicio.obtener('token', 40)).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
      });
    });

    it('un error inesperado al consultar la devolución se propaga como error genérico', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: DEVUELTO, error: null },
        devoluciones: { data: null, error: { message: 'connection reset' } },
      });

      await expect(servicio.obtener('token', 40)).rejects.toThrow('connection reset');
    });

    it('propaga un error de negocio al consultar el reporte de robo', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: ROBO, error: null },
        reportes_robo_extravio: { data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } },
      });

      await expect(servicio.obtener('token', 40)).rejects.toMatchObject({
        codigo: 'SIN_PERMISO',
      });
    });

    it('un error inesperado al consultar el reporte se propaga como error genérico', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: ROBO, error: null },
        reportes_robo_extravio: { data: null, error: { message: 'connection reset' } },
      });

      await expect(servicio.obtener('token', 40)).rejects.toThrow('connection reset');
    });

    it('un préstamo sin trabajador responde el solicitante con trabajadorId null', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: {
          data: { ...FILA_DETALLE, trabajador_id: null, custodio: 'Externo' },
          error: null,
        },
      });

      expect((await servicio.obtener('token', 40)).solicitante).toEqual({
        trabajadorId: null,
        nombre: 'Externo',
      });
    });

    it('el mensaje de PRESTAMO_NO_EXISTE incluye el id buscado', async () => {
      const { servicio } = crear({
        vista_seguimiento_prestamos: { data: null, error: null },
      });

      await expect(servicio.obtener('token', 99)).rejects.toThrow('El préstamo 99 no existe.');
    });
  });
});
