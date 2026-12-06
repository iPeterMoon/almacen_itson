// Pruebas de integración de la HU9: devolución de un préstamo con firmas y dictamen.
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

const RUTA = '/api/v1/prestamos/40/devolucion';

// PNG de 1x1 válido: el servicio lo reconoce por sus magic bytes.
const PNG =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

const USUARIO = {
  id: 'u-alm',
  nombre: 'Alicia García',
  rol: Rol.Almacenista,
  campusId: 1,
  activo: true,
};

const DEVOLUCION = {
  devolucion_id: 12,
  folio: 'DEV-2026-0001',
  dias_retraso: 2,
  estado_activo: 'EN_REPARACION',
  devuelto_en: '2026-11-25T16:30:00+00:00',
};

const FIRMA = `data:image/png;base64,${PNG}`;

const CUERPO = {
  condicion: 'DANADO',
  descripcionDano: 'Broca trabada',
  observaciones: 'Se entregó con estuche',
  firmaEntrega: FIRMA,
  firmaRecibe: FIRMA,
};

describe('Devolución de préstamos (e2e)', () => {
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
    base.tabla('vista_seguimiento_prestamos', () => ok({ campus_id: 2, estado: 'ACTIVO' }));
    base.funcion('registrar_devolucion', () => ok([DEVOLUCION]));
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  it('sube las firmas, registra el dictamen y responde 201 con el folio DEV-', async () => {
    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(201);

    // La vista se consultó antes de subir para conocer el campus y el estado.
    const consultas = base.consultasA('vista_seguimiento_prestamos');
    expect(consultas).toHaveLength(1);
    expect(filtro(consultas[0], 'eq', 'prestamo_id')).toBe(40);

    expect(base.storage.from).toHaveBeenCalledTimes(2);
    expect(base.storage.from).toHaveBeenNthCalledWith(1, 'firmas');
    expect(base.storage.from).toHaveBeenNthCalledWith(2, 'firmas');
    const llamadasSubida = base.subir.mock.calls as unknown as [string, ...unknown[]][];
    const rutas = llamadasSubida.map(([ruta]) => ruta);
    expect(rutas).toEqual([
      expect.stringMatching(/^2\/[0-9a-f-]+-firma-entrega\.png$/),
      expect.stringMatching(/^2\/[0-9a-f-]+-firma-recibe\.png$/),
    ]);

    expect(base.rpc).toHaveBeenCalledWith('registrar_devolucion', {
      p_prestamo_id: 40,
      p_condicion: 'DANADO',
      p_descripcion_dano: 'Broca trabada',
      p_observaciones: 'Se entregó con estuche',
      p_firma_entrega: rutas[0],
      p_firma_recibe: rutas[1],
    });
    expect(res.body).toEqual({
      devolucionId: 12,
      folio: 'DEV-2026-0001',
      diasRetraso: 2,
      estadoActivo: 'EN_REPARACION',
      devueltoEn: '2026-11-25T16:30:00.000Z',
    });
  });

  it('pasa la fecha de devolución elegida a la RPC', async () => {
    await http()
      .post(RUTA)
      .set(autenticado())
      .send({ ...CUERPO, devueltoEn: '2026-11-24T20:15:00.000Z' })
      .expect(201);

    expect(base.rpc).toHaveBeenCalledWith(
      'registrar_devolucion',
      expect.objectContaining({ p_devuelto_en: '2026-11-24T20:15:00.000Z' }),
    );
  });

  it('responde 400 y no sube firmas si la fecha de devolución no es válida', async () => {
    const res = await http()
      .post(RUTA)
      .set(autenticado())
      .send({ ...CUERPO, devueltoEn: '25/11/2026' })
      .expect(400);

    expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
    expect(base.subir).not.toHaveBeenCalled();
  });

  it('acepta buen estado sin descripción y deja el activo disponible', async () => {
    base.funcion('registrar_devolucion', () =>
      ok([{ ...DEVOLUCION, estado_activo: 'DISPONIBLE', dias_retraso: 0 }]),
    );

    const res = await http()
      .post(RUTA)
      .set(autenticado())
      .send({ condicion: 'BUEN_ESTADO', firmaEntrega: FIRMA, firmaRecibe: FIRMA })
      .expect(201);

    expect(base.rpc).toHaveBeenCalledWith(
      'registrar_devolucion',
      expect.objectContaining({ p_condicion: 'BUEN_ESTADO', p_descripcion_dano: undefined }),
    );
    expect(res.body).toMatchObject({ estadoActivo: 'DISPONIBLE', diasRetraso: 0 });
  });

  it('responde 400 y no sube firmas si el dictamen está incompleto', async () => {
    const casos = [
      { ...CUERPO, descripcionDano: undefined },
      { ...CUERPO, descripcionDano: '   ' },
      { ...CUERPO, condicion: 'REGULAR' },
      { ...CUERPO, firmaRecibe: undefined },
    ];

    for (const cuerpo of casos) {
      const res = await http().post(RUTA).set(autenticado()).send(cuerpo).expect(400);
      expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
    }
    expect(base.storage.from).not.toHaveBeenCalled();
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 404 si el préstamo no existe o no es del campus del usuario', async () => {
    base.tabla('vista_seguimiento_prestamos', () => ok(null));

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(404);

    expect(res.body).toMatchObject({ codigo: 'PRESTAMO_NO_EXISTE' });
    expect(base.storage.from).not.toHaveBeenCalled();
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 409 antes de subir si el préstamo ya está cerrado', async () => {
    base.tabla('vista_seguimiento_prestamos', () => ok({ campus_id: 2, estado: 'DEVUELTO' }));

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(409);

    expect(res.body).toMatchObject({ codigo: 'PRESTAMO_CERRADO' });
    expect(base.storage.from).not.toHaveBeenCalled();
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 422 si una firma no es una imagen válida', async () => {
    const res = await http()
      .post(RUTA)
      .set(autenticado())
      .send({ ...CUERPO, firmaEntrega: Buffer.from('no soy una imagen').toString('base64') })
      .expect(422);

    expect(res.body).toMatchObject({ codigo: 'FIRMA_INVALIDA' });
    expect(base.storage.from).not.toHaveBeenCalled();
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('responde 422 si Storage no puede subir una firma', async () => {
    base.subir.mockImplementationOnce(() => Promise.resolve(fallo('Bucket no disponible')));

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(422);

    expect(res.body).toMatchObject({ codigo: 'FIRMA_NO_SUBIDA' });
    expect(base.rpc).not.toHaveBeenCalled();
  });

  it('traduce los errores de la RPC y responde con su estado HTTP', async () => {
    base.funcion('registrar_devolucion', () =>
      fallo('PRESTAMO_CERRADO: El préstamo ya está cerrado (devuelto).'),
    );

    const res = await http().post(RUTA).set(autenticado()).send(CUERPO).expect(409);

    expect(res.body).toMatchObject({
      codigo: 'PRESTAMO_CERRADO',
      mensaje: 'El préstamo ya está cerrado (devuelto).',
    });
  });

  it('responde 401 sin token y no consulta la base', async () => {
    const res = await http().post(RUTA).send(CUERPO).expect(401);

    expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
    expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
  });
});
