// Pruebas de integración de la HU10 (historial y detalle de préstamos). Pasan por
// las guardias, el ValidationPipe, el controlador, el servicio real y el filtro de
// errores. Solo se reemplaza Supabase por la base falsa.
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { UsuarioSesionRepository } from '../src/comun/autenticacion/usuario-sesion.repository';
import { Rol } from '../src/comun/tipos/usuario-autenticado';
import { configurarApp } from '../src/configurar-app';
import { SupabaseService } from '../src/supabase/supabase.service';
import { crearBaseFalsa, ok } from './apoyo/base-falsa';

const RUTA = '/api/v1/prestamos';

const USUARIO = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  activo: true,
};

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
};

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

describe('Préstamos, historial y detalle (e2e)', () => {
  let app: INestApplication;
  const base = crearBaseFalsa();
  const sesionFalsa = {
    idDeToken: jest.fn((token: string) => Promise.resolve(token === 'valido' ? USUARIO.id : null)),
    buscarPorId: jest.fn(() => Promise.resolve(USUARIO)),
  };

  beforeAll(async () => {
    const modulo = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(UsuarioSesionRepository)
      .useValue(sesionFalsa)
      .overrideProvider(SupabaseService)
      .useValue(base.supabase)
      .compile();
    app = modulo.createNestApplication();
    app.useLogger(false);
    configurarApp(app);
    await app.init();
  });

  afterAll(async () => {
    await app.close();
  });

  beforeEach(() => {
    jest.clearAllMocks();
    base.reiniciar();
    base.funcion('buscar_prestamos', () => ok([{ ...FILA_HISTORIAL, total_resultados: 2 }]));
    base.tabla('vista_seguimiento_prestamos', () => ok(FILA_DETALLE));
    base.tabla('devoluciones', () => ok(DEVOLUCION));
    base.tabla('reportes_robo_extravio', () => ok(REPORTE));
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  describe('GET /api/v1/prestamos/historial', () => {
    it('devuelve los préstamos con su cumplimiento y total', async () => {
      const res = await http().get(`${RUTA}/historial`).set(autenticado()).expect(200);

      expect(res.body).toEqual({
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
        total: 2,
        pagina: 1,
        porPagina: 8,
      });
      expect(base.supabase.clienteDeUsuario).toHaveBeenCalledWith('valido');
    });

    it('pasa el texto, todos los seguimientos y la paginación a buscar_prestamos', async () => {
      await http()
        .get(`${RUTA}/historial`)
        .query({ q: '  taladro  ', pagina: '2', porPagina: '10' })
        .set(autenticado())
        .expect(200);

      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 10,
        p_desplazar: 10,
        p_texto: 'taladro',
      });
    });

    it('en una página fuera de rango recupera el total real', async () => {
      base.funcion('buscar_prestamos', (parametros) =>
        Number(parametros.p_limite) === 1 && Number(parametros.p_desplazar) === 0
          ? ok([{ ...FILA_HISTORIAL, total_resultados: 2 }])
          : ok([]),
      );

      const res = await http()
        .get(`${RUTA}/historial`)
        .query({ pagina: '5' })
        .set(autenticado())
        .expect(200);

      expect(res.body).toEqual({
        datos: [],
        total: 2,
        pagina: 5,
        porPagina: 8,
      });
      expect(base.rpc).toHaveBeenNthCalledWith(2, 'buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 1,
        p_desplazar: 0,
      });
    });

    it('responde 400 con un texto inválido o paginación fuera de rango', async () => {
      for (const query of [{ q: 'a' }, { q: 'taladro%' }, { pagina: '0' }, { porPagina: '51' }]) {
        const res = await http()
          .get(`${RUTA}/historial`)
          .query(query)
          .set(autenticado())
          .expect(400);
        expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      }
      expect(base.rpc).not.toHaveBeenCalled();
    });

    it('responde 401 sin token y no llama a la base', async () => {
      const res = await http().get(`${RUTA}/historial`).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });
  });

  describe('GET /api/v1/prestamos/:id', () => {
    it('devuelve el detalle activo sin consultar devoluciones ni reportes', async () => {
      const res = await http().get(`${RUTA}/40`).set(autenticado()).expect(200);

      expect(res.body).toMatchObject({
        id: 40,
        folio: 'PRE-2026-0040',
        boletaFolio: 'BOL-2026-0045',
        numeroSolicitud: 'SOL-2026-008',
        campusId: 1,
        estado: 'ACTIVO',
        cumplimiento: 'VIGENTE',
        activo: {
          id: 4,
          codigo: 'TAL-001',
          nombre: 'Taladro inalámbrico',
          modelo: 'DCD771',
          numeroSerie: 'SN-TAL-001',
        },
        solicitante: { trabajadorId: 15, nombre: 'Juan Pérez Soto' },
        devolucion: null,
        reporteRobo: null,
      });
      expect(base.consultasA('vista_seguimiento_prestamos')).toHaveLength(1);
      expect(base.consultasA('devoluciones')).toHaveLength(0);
      expect(base.consultasA('reportes_robo_extravio')).toHaveLength(0);
    });

    it('incluye la devolución y el cumplimiento con retraso', async () => {
      base.tabla('vista_seguimiento_prestamos', () =>
        ok({
          ...FILA_DETALLE,
          estado: 'DEVUELTO',
          seguimiento: 'DEVUELTO',
          dias_restantes: null,
          dias_retraso: 2,
          devuelto_en: DEVOLUCION.devuelto_en,
          condicion: DEVOLUCION.condicion,
        }),
      );

      const res = await http().get(`${RUTA}/40`).set(autenticado()).expect(200);

      expect(res.body).toMatchObject({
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
      expect(base.consultasA('devoluciones')).toHaveLength(1);
      expect(base.consultasA('reportes_robo_extravio')).toHaveLength(0);
    });

    it('marca CON_RETRASO si la devolución fue el mismo día pero después de la hora', async () => {
      base.tabla('vista_seguimiento_prestamos', () =>
        ok({
          ...FILA_DETALLE,
          estado: 'DEVUELTO',
          seguimiento: 'DEVUELTO',
          dias_restantes: null,
          dias_retraso: 0,
          fecha_prevista: '2026-11-23T10:00:00.000Z',
          devuelto_en: '2026-11-23T17:00:00.000Z',
          condicion: 'BUEN_ESTADO',
        }),
      );
      base.tabla('devoluciones', () =>
        ok({
          ...DEVOLUCION,
          devuelto_en: '2026-11-23T17:00:00.000Z',
          dias_retraso: 0,
        }),
      );

      const res = await http().get(`${RUTA}/40`).set(autenticado()).expect(200);

      expect(res.body).toMatchObject({
        estado: 'DEVUELTO',
        cumplimiento: 'CON_RETRASO',
        diasRetraso: 0,
      });
    });

    it('incluye el reporte cuando el préstamo es robo o extravío', async () => {
      base.tabla('vista_seguimiento_prestamos', () =>
        ok({
          ...FILA_DETALLE,
          estado: 'ROBO_EXTRAVIO',
          seguimiento: 'ROBO_EXTRAVIO',
          dias_restantes: null,
          dias_retraso: null,
        }),
      );

      const res = await http().get(`${RUTA}/40`).set(autenticado()).expect(200);

      expect(res.body).toMatchObject({
        estado: 'ROBO_EXTRAVIO',
        cumplimiento: 'ROBO_EXTRAVIO',
        devolucion: null,
        reporteRobo: {
          folio: 'ROBO-2026-0003',
          declaracion: 'No se localizó el equipo en el almacén.',
          reportadoEn: '2026-11-26T18:00:00.000Z',
        },
      });
      expect(base.consultasA('devoluciones')).toHaveLength(0);
      expect(base.consultasA('reportes_robo_extravio')).toHaveLength(1);
    });

    it('incluye los datos del incidente del reporte (AI-103)', async () => {
      base.tabla('vista_seguimiento_prestamos', () =>
        ok({
          ...FILA_DETALLE,
          estado: 'ROBO_EXTRAVIO',
          seguimiento: 'ROBO_EXTRAVIO',
          dias_restantes: null,
          dias_retraso: null,
        }),
      );
      base.tabla('reportes_robo_extravio', () =>
        ok({
          ...REPORTE,
          tipo: 'ROBO',
          fecha_incidente: '2026-11-25',
          hora_incidente: '14:30:00',
          lugar: 'Estacionamiento norte',
        }),
      );

      const res = await http().get(`${RUTA}/40`).set(autenticado()).expect(200);

      expect(res.body.reporteRobo).toEqual({
        folio: 'ROBO-2026-0003',
        declaracion: 'No se localizó el equipo en el almacén.',
        reportadoEn: '2026-11-26T18:00:00.000Z',
        tipo: 'ROBO',
        fechaIncidente: '2026-11-25',
        horaIncidente: '14:30',
        lugar: 'Estacionamiento norte',
      });
    });

    it('un reporte anterior a AI-103 trae los datos del incidente en null', async () => {
      base.tabla('vista_seguimiento_prestamos', () =>
        ok({
          ...FILA_DETALLE,
          estado: 'ROBO_EXTRAVIO',
          seguimiento: 'ROBO_EXTRAVIO',
          dias_restantes: null,
          dias_retraso: null,
        }),
      );

      const res = await http().get(`${RUTA}/40`).set(autenticado()).expect(200);

      expect(res.body.reporteRobo).toMatchObject({
        tipo: null,
        fechaIncidente: null,
        horaIncidente: null,
        lugar: null,
      });
    });

    it('responde 404 si el préstamo no existe o es de otro campus', async () => {
      base.tabla('vista_seguimiento_prestamos', () => ok(null));

      const res = await http().get(`${RUTA}/99`).set(autenticado()).expect(404);

      expect(res.body).toMatchObject({ codigo: 'PRESTAMO_NO_EXISTE' });
      expect(base.consultasA('devoluciones')).toHaveLength(0);
      expect(base.consultasA('reportes_robo_extravio')).toHaveLength(0);
    });

    it('responde 400 con un id que no es número', async () => {
      await http().get(`${RUTA}/abc`).set(autenticado()).expect(400);
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });

    it('responde 400 con un id fuera del rango seguro', async () => {
      const res = await http().get(`${RUTA}/99999999999999999999`).set(autenticado()).expect(400);

      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });

    it('responde 401 sin token y no llama a la base', async () => {
      const res = await http().get(`${RUTA}/40`).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });
  });
});
