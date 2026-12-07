// Pruebas de integración de la HU9 (búsqueda de préstamos activos). Pasan por las
// guardias, el ValidationPipe, el controlador, el servicio real y el filtro de
// errores. Solo se reemplaza Supabase por la base falsa.
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { UsuarioSesionRepository } from '../src/comun/autenticacion/usuario-sesion.repository';
import { Rol } from '../src/comun/tipos/usuario-autenticado';
import { configurarApp } from '../src/configurar-app';
import { SupabaseService } from '../src/supabase/supabase.service';
import { crearBaseFalsa, fallo, ok } from './apoyo/base-falsa';

const RUTA = '/api/v1/prestamos/activos';

const USUARIO = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  activo: true,
};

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
};

describe('Préstamos activos, búsqueda (e2e)', () => {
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
    base.funcion('buscar_prestamos', () => ok([{ ...FILA_ACTIVO, total_resultados: 1 }]));
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  describe('GET /api/v1/prestamos/activos', () => {
    it('devuelve los préstamos activos con custodio, fechas y días de retraso', async () => {
      const res = await http().get(RUTA).set(autenticado()).expect(200);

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
            seguimiento: 'VENCIDO',
            diasRestantes: null,
            diasRetraso: 2,
          },
        ],
        total: 1,
        pagina: 1,
        porPagina: 8,
      });
      expect(base.supabase.clienteDeUsuario).toHaveBeenCalledWith('valido');
    });

    it('no la confunde con el detalle /prestamos/:id', async () => {
      await http().get(RUTA).set(autenticado()).expect(200);

      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', expect.anything());
      expect(base.consultasA('vista_seguimiento_prestamos')).toHaveLength(0);
    });

    it('pasa el texto recortado, solo los seguimientos activos y la paginación', async () => {
      await http()
        .get(RUTA)
        .query({ q: '  TAL-001  ', pagina: '2', porPagina: '10' })
        .set(autenticado())
        .expect(200);

      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'],
        p_trabajador_id: undefined,
        p_limite: 10,
        p_desplazar: 10,
        p_texto: 'TAL-001',
      });
    });

    it('sin coincidencias responde 200 con datos vacíos', async () => {
      base.funcion('buscar_prestamos', () => ok([]));

      const res = await http().get(RUTA).query({ q: 'inexistente' }).set(autenticado()).expect(200);

      expect(res.body).toEqual({ datos: [], total: 0, pagina: 1, porPagina: 8 });
    });

    it('responde 400 con un texto inválido, paginación fuera de rango o filtros del panel', async () => {
      for (const query of [
        { q: 'a' },
        { q: 'taladro%' },
        { pagina: '0' },
        { porPagina: '51' },
        { estado: 'VENCIDO' },
        { trabajadorId: '15' },
      ]) {
        const res = await http().get(RUTA).query(query).set(autenticado()).expect(400);
        expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      }
      expect(base.rpc).not.toHaveBeenCalled();
    });

    it('traduce un error de la base a su código HTTP', async () => {
      base.funcion('buscar_prestamos', () => fallo('SIN_PERMISO: La cuenta no está activa.'));

      const res = await http().get(RUTA).set(autenticado()).expect(403);

      expect(res.body).toMatchObject({ codigo: 'SIN_PERMISO' });
    });

    it('responde 401 sin token y no llama a la base', async () => {
      const res = await http().get(RUTA).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });
  });
});
