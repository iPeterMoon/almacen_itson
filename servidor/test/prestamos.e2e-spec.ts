// Pruebas de integración de la HU10 (panel de préstamos activos, AI-110). Pasan por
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
};

// Préstamos por seguimiento que "hay" en la base falsa.
const TOTALES: Record<string, number> = { VIGENTE: 5, PROXIMO_A_VENCER: 1, VENCIDO: 3 };

describe('Préstamos (e2e)', () => {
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
    // Responde una fila con el total de los seguimientos pedidos.
    base.funcion('buscar_prestamos', (p) => {
      const total = (p.p_seguimientos as string[]).reduce((s, x) => s + TOTALES[x], 0);
      return ok([{ ...FILA, total_resultados: total }]);
    });
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  describe('GET /api/v1/prestamos', () => {
    it('devuelve la página con el total y los conteos por estado', async () => {
      const res = await http().get(RUTA).set(autenticado()).expect(200);

      expect(res.body).toMatchObject({
        datos: [
          {
            id: 40,
            codigo: 'TAL-001',
            custodio: 'Juan Pérez Soto',
            seguimiento: 'VENCIDO',
            diasRetraso: 2,
          },
        ],
        total: 9,
        pagina: 1,
        porPagina: 8,
        conteos: { VIGENTE: 5, PROXIMO_A_VENCER: 1, VENCIDO: 3 },
      });
      expect(base.supabase.clienteDeUsuario).toHaveBeenCalledWith('valido');
    });

    it('pasa estado, custodio y página a buscar_prestamos', async () => {
      const res = await http()
        .get(RUTA)
        .query({ estado: 'PROXIMO_A_VENCER', trabajadorId: '15', pagina: '2', porPagina: '10' })
        .set(autenticado())
        .expect(200);

      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: ['PROXIMO_A_VENCER'],
        p_trabajador_id: 15,
        p_limite: 10,
        p_desplazar: 10,
      });
      expect(res.body).toMatchObject({ total: 1, pagina: 2, porPagina: 10 });
    });

    it('pasa la búsqueda q a buscar_prestamos sin espacios a los lados', async () => {
      await http()
        .get(RUTA)
        .query({ q: '  sierra ', estado: 'VIGENTE' })
        .set(autenticado())
        .expect(200);

      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: ['VIGENTE'],
        p_trabajador_id: undefined,
        p_limite: 8,
        p_desplazar: 0,
        p_texto: 'sierra',
      });
    });

    it('responde 400 con un estado cerrado, un custodio o una búsqueda inválidos', async () => {
      for (const query of [
        { estado: 'DEVUELTO' },
        { trabajadorId: 'abc' },
        { porPagina: '51' },
        { q: 'a' },
      ]) {
        const res = await http().get(RUTA).query(query).set(autenticado()).expect(400);
        expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      }
      expect(base.rpc).not.toHaveBeenCalled();
    });

    it('responde 401 sin token y no llama a la base', async () => {
      const res = await http().get(RUTA).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });
  });
});
