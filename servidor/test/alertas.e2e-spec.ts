// Pruebas de integración de la HU10 (avisos de préstamos vencidos). Pasan por las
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
import { crearBaseFalsa, ok } from './apoyo/base-falsa';

const RUTA = '/api/v1/notificaciones';

const USUARIO = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  activo: true,
};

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

describe('Notificaciones (e2e)', () => {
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
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  describe('GET /api/v1/notificaciones', () => {
    it('devuelve los avisos no leídos con su conteo', async () => {
      base.funcion('obtener_notificaciones', () => ok([AVISO]));

      const res = await http().get(RUTA).set(autenticado()).expect(200);

      expect(res.body).toEqual({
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
      expect(base.supabase.clienteDeUsuario).toHaveBeenCalledWith('valido');
      expect(base.rpc).toHaveBeenCalledWith('obtener_notificaciones');
    });

    it('sin avisos devuelve lista vacía y cero no leídas', async () => {
      base.funcion('obtener_notificaciones', () => ok([]));

      const res = await http().get(RUTA).set(autenticado()).expect(200);

      expect(res.body).toEqual({ notificaciones: [], noLeidas: 0 });
    });

    it('responde 401 sin token y no llama a la base', async () => {
      const res = await http().get(RUTA).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });
  });

  describe('PATCH /api/v1/notificaciones/leidas', () => {
    // La primera consulta es el update y la segunda el conteo de las que quedan.
    function notificaciones(actualizadas: unknown[], restantes: number) {
      base.tabla('notificaciones', (consulta) =>
        consulta.llamadas.some(([metodo]) => metodo === 'update')
          ? ok(actualizadas)
          : ok(null, restantes),
      );
    }

    it('con id marca un solo aviso y devuelve el conteo restante', async () => {
      notificaciones([{ id: 12 }], 2);

      const res = await http()
        .patch(`${RUTA}/leidas`)
        .set(autenticado())
        .send({ id: 12 })
        .expect(200);

      expect(res.body).toEqual({ actualizadas: 1, noLeidas: 2 });
      const [actualizacion, conteo] = base.consultasA('notificaciones');
      expect(actualizacion.llamadas).toEqual(
        expect.arrayContaining([
          ['update', { leida_en: expect.any(String) }],
          ['eq', 'usuario_id', 'u-alm'],
          ['is', 'leida_en', null],
          ['eq', 'id', 12],
          ['select', 'id'],
        ]),
      );
      expect(conteo.llamadas).toEqual(
        expect.arrayContaining([
          ['select', 'id', { count: 'exact', head: true }],
          ['eq', 'usuario_id', 'u-alm'],
          ['is', 'leida_en', null],
        ]),
      );
    });

    it('sin body marca todos los avisos no leídos del usuario', async () => {
      notificaciones([{ id: 12 }, { id: 13 }], 0);

      const res = await http().patch(`${RUTA}/leidas`).set(autenticado()).expect(200);

      expect(res.body).toEqual({ actualizadas: 2, noLeidas: 0 });
      const [actualizacion] = base.consultasA('notificaciones');
      expect(actualizacion.llamadas).not.toEqual(
        expect.arrayContaining([['eq', 'id', expect.anything()]]),
      );
    });

    it('con id inexistente responde cero actualizadas y no filtra avisos ajenos', async () => {
      notificaciones([], 1);

      const res = await http()
        .patch(`${RUTA}/leidas`)
        .set(autenticado())
        .send({ id: 99 })
        .expect(200);

      expect(res.body).toEqual({ actualizadas: 0, noLeidas: 1 });
    });

    it('rechaza un id inválido con 400 antes de llamar a la base', async () => {
      const res = await http()
        .patch(`${RUTA}/leidas`)
        .set(autenticado())
        .send({ id: 0 })
        .expect(400);

      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });

    it('rechaza campos que no están en el contrato', async () => {
      const res = await http()
        .patch(`${RUTA}/leidas`)
        .set(autenticado())
        .send({ id: 12, usuarioId: 'otro' })
        .expect(400);

      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });

    it('responde 401 sin token', async () => {
      const res = await http().patch(`${RUTA}/leidas`).send({ id: 12 }).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
    });
  });
});
