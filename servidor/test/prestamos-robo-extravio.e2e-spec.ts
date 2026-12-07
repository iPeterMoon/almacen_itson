// Pruebas de integración de la HU9 E4 (AI-99): reporte de robo o extravío de un préstamo.
// Pasan por las guardias, el ValidationPipe, el controlador, el servicio real y el
// filtro de errores. Solo se reemplazan Supabase y la sesión por dobles de prueba.
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { UsuarioSesionRepository } from '../src/comun/autenticacion/usuario-sesion.repository';
import { Rol } from '../src/comun/tipos/usuario-autenticado';
import { configurarApp } from '../src/configurar-app';
import { SupabaseService } from '../src/supabase/supabase.service';
import { crearBaseFalsa, fallo, filtro, ok } from './apoyo/base-falsa';

const RUTA = '/api/v1/prestamos/40/robo-extravio';

const USUARIO = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  activo: true,
};

const CUERPO = { declaracion: 'Me robaron el taladro del carro en el estacionamiento.' };

describe('Robo o extravío de préstamos (e2e)', () => {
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
    base.tabla('vista_seguimiento_prestamos', () => ok({ campus_id: 2 }));
    base.funcion('reportar_robo_extravio', () => ok('ROB-2026-0001'));
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  it('registra el reporte y responde 201 con el folio ROB-', async () => {
    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(201);

    const consultas = base.consultasA('vista_seguimiento_prestamos');
    expect(consultas).toHaveLength(1);
    expect(filtro(consultas[0], 'eq', 'prestamo_id')).toBe(40);
    expect(base.rpc).toHaveBeenCalledWith('reportar_robo_extravio', {
      p_prestamo_id: 40,
      p_declaracion: CUERPO.declaracion,
    });
    expect(base.supabase.clienteDeUsuario).toHaveBeenCalledWith('valido');
    expect(res.body).toEqual({ folio: 'ROB-2026-0001' });
  });

  it('manda los datos del incidente a la RPC (AI-103)', async () => {
    await http()
      .post(RUTA)
      .set(autenticado())
      .send({
        ...CUERPO,
        tipo: 'EXTRAVIO',
        fechaIncidente: '2026-11-24',
        horaIncidente: '09:15',
        lugar: ' Taller ',
      })
      .expect(201);

    expect(base.rpc).toHaveBeenCalledWith('reportar_robo_extravio', {
      p_prestamo_id: 40,
      p_declaracion: CUERPO.declaracion,
      p_tipo: 'EXTRAVIO',
      p_fecha_incidente: '2026-11-24',
      p_hora_incidente: '09:15',
      p_lugar: 'Taller',
    });
  });

  it('responde 400 con datos del incidente inválidos, sin llamar a la base', async () => {
    for (const extra of [
      { tipo: 'OTRO' },
      { fechaIncidente: '24/11/2026' },
      { fechaIncidente: '2026-11-24', horaIncidente: '25:00' },
      { horaIncidente: '10:00' },
      { lugar: 'a'.repeat(101) },
    ]) {
      const res = await http()
        .post(RUTA)
        .set(autenticado())
        .send({ ...CUERPO, ...extra })
        .expect(400);
      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
    }
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 422 si la base rechaza la fecha del incidente', async () => {
    base.funcion('reportar_robo_extravio', () => ({
      data: null,
      error: { message: 'FECHA_INCIDENTE_INVALIDA: La fecha del incidente no puede ser futura.' },
    }));

    const res = await http()
      .post(RUTA)
      .set(autenticado())
      .send({ ...CUERPO, fechaIncidente: '2030-01-01' })
      .expect(422);

    expect(res.body).toMatchObject({
      codigo: 'FECHA_INCIDENTE_INVALIDA',
      mensaje: 'La fecha del incidente no puede ser futura.',
    });
  });

  it('acepta una declaración corta y la manda sin los espacios de las orillas', async () => {
    await http().post(RUTA).set(autenticado()).send({ declaracion: '  Se perdió  ' }).expect(201);

    expect(base.rpc).toHaveBeenCalledWith('reportar_robo_extravio', {
      p_prestamo_id: 40,
      p_declaracion: 'Se perdió',
    });
  });

  // Borde del CHECK reportes_robo_extravio_declaracion_ck de la base (255).
  it('acepta una declaración de 255 caracteres', async () => {
    await http()
      .post(RUTA)
      .set(autenticado())
      .send({ declaracion: 'a'.repeat(255) })
      .expect(201);

    expect(base.rpc).toHaveBeenCalledWith(
      'reportar_robo_extravio',
      expect.objectContaining({ p_declaracion: 'a'.repeat(255) }),
    );
  });

  it('responde 400 si la declaración falta, está vacía o es muy larga, sin llamar a la base', async () => {
    const casos = [
      {},
      { declaracion: '' },
      { declaracion: '   ' },
      { declaracion: 12 },
      { declaracion: 'a'.repeat(256) },
      { ...CUERPO, folio: 'ROB-1' },
    ];

    for (const cuerpo of casos) {
      const res = await http().post(RUTA).set(autenticado()).send(cuerpo).expect(400);
      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
    }
    expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('manda el mensaje en español cuando falta la declaración', async () => {
    const res = await http().post(RUTA).set(autenticado()).send({ declaracion: ' ' }).expect(400);

    expect(res.body.detalles).toContain('Captura la declaración del trabajador.');
  });

  it('responde 400 si el id no es un entero positivo válido', async () => {
    for (const id of ['abc', '0', '99999999999999999999']) {
      const res = await http()
        .post(`/api/v1/prestamos/${id}/robo-extravio`)
        .set(autenticado())
        .send(CUERPO)
        .expect(400);
      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
    }
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 404 si el préstamo no existe o no es del campus del usuario', async () => {
    base.tabla('vista_seguimiento_prestamos', () => ok(null));

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(404);

    expect(res.body).toMatchObject({
      codigo: 'PRESTAMO_NO_EXISTE',
      mensaje: 'El préstamo 40 no existe.',
    });
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 409 si el préstamo ya está devuelto o reportado', async () => {
    base.funcion('reportar_robo_extravio', () =>
      fallo('PRESTAMO_CERRADO: El préstamo ya está cerrado (robo_extravio).'),
    );

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(409);

    expect(res.body).toMatchObject({
      codigo: 'PRESTAMO_CERRADO',
      mensaje: 'El préstamo ya está cerrado (robo_extravio).',
    });
  });

  it('responde 403 si la base rechaza el campus del activo', async () => {
    base.funcion('reportar_robo_extravio', () =>
      fallo('CAMPUS_DISTINTO: El activo pertenece a otro campus.'),
    );

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(403);

    expect(res.body).toMatchObject({ codigo: 'CAMPUS_DISTINTO' });
  });

  it('responde 401 sin token y no consulta la base', async () => {
    const res = await http().post(RUTA).send(CUERPO).expect(401);

    expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
    expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
  });
});
