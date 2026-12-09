// Pruebas de integración API + base de la HU9 (devolución y robo o extravío).
// Nada se simula: la petición recorre la API completa, inicia sesión en Supabase Auth,
// sube firmas y ejecuta las funciones de PostgreSQL de la base de pruebas.
//
// La devolución con retraso no se prueba aquí: la API no deja fechar un préstamo en el
// pasado y los únicos vencidos de la base de pruebas los usan HU8 y HU10, así que
// devolver uno lo gastaría para siempre. El cálculo de días de retraso lo cubren
// supabase/pruebas/probar.py ("HU9 E1/E3") y devoluciones.service.spec.ts.
//
// Correr con: npm run test:integracion -- devolucion-hu9.integracion.ts
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../../src/app.module';
import { configurarApp } from '../../src/configurar-app';
import { SupabaseService } from '../../src/supabase/supabase.service';
import { ActivoDePrueba, DatosDePrueba, Firmas } from './datos-prueba';

// Usuarios de los seeds de demostración, publicados en el README.
const ALMACENISTA_NAINARI = { usuario: 'almacen.nainari@itson.mx', contrasena: 'demo1234' };
const ALMACENISTA_CENTRO = {
  usuario: 'almacenista.centro@almacenes.test',
  contrasena: 'Almacen-Dev-2026',
};

// PNG válido de 1x1 pixel.
const FIRMA_PNG =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

// La devolución recibe las firmas en base64, no las rutas ya subidas.
const FIRMAS_DEVOLUCION = { firmaEntrega: FIRMA_PNG, firmaRecibe: FIRMA_PNG };

const DANO = 'Broca trabada (prueba de integración HU9)';
const DECLARACION = 'Se lo robaron del carro (prueba de integración HU9).';
const LUGAR = 'Estacionamiento norte';

const FOLIO_PRE = /^PRE-\d{4}-\d+$/;
const FOLIO_DEV = /^DEV-\d{4}-\d+$/;
const FOLIO_ROB = /^ROB-\d{4}-\d+$/;

// Fecha de hoy en Hermosillo (AAAA-MM-DD), la zona con la que la base valida el incidente.
function hoyEnHermosillo(): string {
  return new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Hermosillo' }).format(new Date());
}

interface Sesion {
  token: string;
  campusId: number;
}

interface Trabajador {
  id: number;
  nombre: string;
}

interface Prestado {
  activo: ActivoDePrueba;
  prestamoId: number;
}

interface RespuestaDevolucion {
  devolucionId: number;
  folio: string;
  diasRetraso: number;
  estadoActivo: string;
  devueltoEn: string;
}

interface RespuestaDetalle {
  id: number;
  folio: string;
  estado: string;
  seguimiento: string;
  devueltoEn: string | null;
  devolucion: {
    folio: string;
    devueltoEn: string;
    condicion: string;
    descripcionDano: string | null;
    observaciones: string | null;
    diasRetraso: number;
  } | null;
  reporteRobo: {
    folio: string;
    declaracion: string;
    reportadoEn: string;
    tipo: string | null;
    fechaIncidente: string | null;
    horaIncidente: string | null;
    lugar: string | null;
  } | null;
}

describe('HU9: devolución y robo o extravío (API + base de pruebas)', () => {
  let app: INestApplication;
  let nainari: Sesion;
  let centro: Sesion;
  let datosNainari: DatosDePrueba;
  let datosCentro: DatosDePrueba;
  let firmasNainari: Firmas | undefined;
  let firmasCentro: Firmas | undefined;
  let buenEstado: Prestado;
  let danado: Prestado;
  let robado: Prestado;

  beforeAll(async () => {
    const modulo = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = modulo.createNestApplication();
    app.useLogger(['error', 'fatal']);
    configurarApp(app, { swagger: false });
    await app.init();

    nainari = await iniciarSesion(ALMACENISTA_NAINARI);
    centro = await iniciarSesion(ALMACENISTA_CENTRO);

    const supabase = app.get(SupabaseService);
    datosNainari = new DatosDePrueba(supabase.clienteDeUsuario(nainari.token), nainari.campusId);
    datosCentro = new DatosDePrueba(supabase.clienteDeUsuario(centro.token), centro.campusId);

    firmasNainari = {
      recibe: await subirFirma(nainari.token, 'RECIBE'),
      entrega: await subirFirma(nainari.token, 'ENTREGA'),
    };
    firmasCentro = {
      recibe: await subirFirma(centro.token, 'RECIBE'),
      entrega: await subirFirma(centro.token, 'ENTREGA'),
    };

    await datosNainari.limpiarRestos(firmasNainari);
    await datosCentro.limpiarRestos(firmasCentro);
    await datosNainari.darDeBajaRobados();
    await datosCentro.darDeBajaRobados();

    // Se prefiere un trabajador sin préstamos vencidos; un vencido no bloquea la boleta.
    const resTrabajadores = await responder(200, get(nainari.token, '/trabajadores?limite=50'));
    const trabajadores = (resTrabajadores.body as { datos: Trabajador[] }).datos;
    const idsConVencido = await datosNainari.trabajadoresConVencido();
    const solicitante = trabajadores.find((t) => !idsConVencido.includes(t.id)) ?? trabajadores[0];
    if (!solicitante) throw new Error('No hay trabajadores en Náinari.');

    const activos = [
      await datosNainari.crearActivo('Taladro HU9 buen estado'),
      await datosNainari.crearActivo('Taladro HU9 dañado'),
      await datosNainari.crearActivo('Taladro HU9 robado'),
    ];
    await responder(
      201,
      post(nainari.token, '/boletas', {
        trabajadorId: solicitante.id,
        numeroSolicitud: datosNainari.etiqueta,
        herramientas: activos.map((activo) => ({ activoId: activo.id, diasPrestamo: 3 })),
        firmaRecibe: firmasNainari.recibe,
        firmaEntrega: firmasNainari.entrega,
      }),
    );

    [buenEstado, danado, robado] = await Promise.all(activos.map(prestamoAbiertoDe));
  });

  afterAll(async () => {
    const tareas: Promise<void>[] = [];
    if (datosNainari && firmasNainari) {
      tareas.push(datosNainari.limpiar(firmasNainari), datosNainari.darDeBajaRobados());
    }
    if (datosCentro && firmasCentro) tareas.push(datosCentro.limpiar(firmasCentro));
    const limpiezas = await Promise.allSettled(tareas);
    await app?.close();
    const fallos = limpiezas.flatMap((l) => (l.status === 'rejected' ? [String(l.reason)] : []));
    if (fallos.length > 0) throw new Error(fallos.join('\n'));
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);

  const get = (token: string, ruta: string) =>
    http().get(`/api/v1${ruta}`).set('Authorization', `Bearer ${token}`);

  const post = (token: string, ruta: string, cuerpo: object) =>
    http().post(`/api/v1${ruta}`).set('Authorization', `Bearer ${token}`).send(cuerpo);

  async function responder(estado: number, peticion: request.Test) {
    const res = await peticion;
    if (res.status !== estado) {
      throw new Error(
        `${peticion.method} ${peticion.url}: se esperaba ${estado} y respondió ${res.status} ${res.text}`,
      );
    }
    return res;
  }

  async function iniciarSesion(credenciales: typeof ALMACENISTA_NAINARI): Promise<Sesion> {
    const res = await http().post('/api/v1/usuarios/sesion').send(credenciales);
    if (res.status !== 200) {
      const err = res.body as { codigo?: string };
      throw new Error(
        `No se pudo entrar como ${credenciales.usuario}: ${res.status} ${err.codigo}`,
      );
    }
    const cuerpo = res.body as { accessToken: string; usuario: { campusId: number | string } };
    return { token: cuerpo.accessToken, campusId: Number(cuerpo.usuario.campusId) };
  }

  async function subirFirma(token: string, tipo: 'RECIBE' | 'ENTREGA'): Promise<string> {
    const res = await responder(
      201,
      post(token, '/boletas/firmas', { tipo, imagenBase64: FIRMA_PNG }),
    );
    return (res.body as { ruta: string }).ruta;
  }

  async function prestamoAbiertoDe(activo: ActivoDePrueba): Promise<Prestado> {
    const prestamo = (await datosNainari.prestamosDe(activo)).find((p) => p.estado === 'ACTIVO');
    if (!prestamo || prestamo.prestamo_id === null) {
      throw new Error(`No se creó el préstamo de ${activo.codigo}.`);
    }
    return { activo, prestamoId: Number(prestamo.prestamo_id) };
  }

  async function estadoDelPrestamo({ activo, prestamoId }: Prestado): Promise<string | null> {
    const prestamos = await datosNainari.prestamosDe(activo);
    return prestamos.find((p) => Number(p.prestamo_id) === prestamoId)?.estado ?? null;
  }

  async function devolver(prestado: Prestado, cuerpo: object): Promise<RespuestaDevolucion> {
    const res = await responder(
      201,
      post(nainari.token, `/prestamos/${prestado.prestamoId}/devolucion`, {
        ...FIRMAS_DEVOLUCION,
        ...cuerpo,
      }),
    );
    return res.body as RespuestaDevolucion;
  }

  async function detalle(id: number): Promise<RespuestaDetalle> {
    const res = await responder(200, get(nainari.token, `/prestamos/${id}`));
    return res.body as RespuestaDetalle;
  }

  // Los dos primeros renglones de la bitácora son iguales para todos: alta y préstamo.
  async function historialTrasPrestamo(activo: ActivoDePrueba) {
    const historial = await datosNainari.historialEstadosDe(activo);
    expect(historial.slice(0, 2)).toEqual([
      { estado_anterior: null, estado_nuevo: 'DISPONIBLE', motivo: 'Alta del activo', folio: null },
      {
        estado_anterior: 'DISPONIBLE',
        estado_nuevo: 'EN_PRESTAMO',
        motivo: 'Préstamo',
        folio: expect.stringMatching(FOLIO_PRE) as string,
      },
    ]);
    return historial.slice(2);
  }

  // -------------------------------------------------------------------------
  // Devolución en buen estado
  // -------------------------------------------------------------------------

  describe('devolución en buen estado', () => {
    let devolucion: RespuestaDevolucion;

    it('cierra el préstamo, genera el folio DEV- y deja el activo disponible', async () => {
      devolucion = await devolver(buenEstado, {
        condicion: 'BUEN_ESTADO',
        observaciones: 'Se entregó con estuche',
      });

      expect(devolucion).toMatchObject({
        devolucionId: expect.any(Number),
        folio: expect.stringMatching(FOLIO_DEV),
        diasRetraso: 0,
        estadoActivo: 'DISPONIBLE',
        devueltoEn: expect.any(String),
      });
      expect(await estadoDelPrestamo(buenEstado)).toBe('DEVUELTO');
      expect(await datosNainari.estadoDe(buenEstado.activo)).toBe('DISPONIBLE');
    });

    it('el detalle incluye la devolución', async () => {
      const res = await detalle(buenEstado.prestamoId);

      expect(res).toMatchObject({
        id: buenEstado.prestamoId,
        estado: 'DEVUELTO',
        seguimiento: 'DEVUELTO',
        devolucion: {
          folio: devolucion.folio,
          condicion: 'BUEN_ESTADO',
          descripcionDano: null,
          observaciones: 'Se entregó con estuche',
          diasRetraso: 0,
        },
        reporteRobo: null,
      });
      expect(res.devueltoEn).toEqual(expect.any(String));
    });

    it('deja el regreso a DISPONIBLE en el historial de estados con el folio DEV-', async () => {
      expect(await historialTrasPrestamo(buenEstado.activo)).toEqual([
        {
          estado_anterior: 'EN_PRESTAMO',
          estado_nuevo: 'DISPONIBLE',
          motivo: 'Devolución',
          folio: devolucion.folio,
        },
      ]);
    });

    it('responde 409 PRESTAMO_CERRADO al devolverlo otra vez', async () => {
      const res = await post(nainari.token, `/prestamos/${buenEstado.prestamoId}/devolucion`, {
        ...FIRMAS_DEVOLUCION,
        condicion: 'BUEN_ESTADO',
      }).expect(409);

      expect(res.body).toMatchObject({ codigo: 'PRESTAMO_CERRADO' });
    });
  });

  // -------------------------------------------------------------------------
  // Devolución con daño
  // -------------------------------------------------------------------------

  describe('devolución con daño', () => {
    let devolucion: RespuestaDevolucion;

    it('responde 404 a otro campus y no toca el préstamo', async () => {
      const res = await post(centro.token, `/prestamos/${danado.prestamoId}/devolucion`, {
        ...FIRMAS_DEVOLUCION,
        condicion: 'BUEN_ESTADO',
      }).expect(404);

      expect(res.body).toMatchObject({ codigo: 'PRESTAMO_NO_EXISTE' });
      expect(await estadoDelPrestamo(danado)).toBe('ACTIVO');
    });

    it('responde 400 si no se describe el daño', async () => {
      await post(nainari.token, `/prestamos/${danado.prestamoId}/devolucion`, {
        ...FIRMAS_DEVOLUCION,
        condicion: 'DANADO',
      }).expect(400);

      expect(await estadoDelPrestamo(danado)).toBe('ACTIVO');
    });

    it('cierra el préstamo y manda el activo a reparación', async () => {
      devolucion = await devolver(danado, { condicion: 'DANADO', descripcionDano: DANO });

      expect(devolucion).toMatchObject({
        folio: expect.stringMatching(FOLIO_DEV),
        diasRetraso: 0,
        estadoActivo: 'EN_REPARACION',
      });
      expect(await estadoDelPrestamo(danado)).toBe('DEVUELTO');
      expect(await datosNainari.estadoDe(danado.activo)).toBe('EN_REPARACION');
    });

    it('guarda la descripción del daño en el detalle y en el historial de estados', async () => {
      const res = await detalle(danado.prestamoId);
      expect(res.devolucion).toMatchObject({
        folio: devolucion.folio,
        condicion: 'DANADO',
        descripcionDano: DANO,
      });

      expect(await historialTrasPrestamo(danado.activo)).toEqual([
        {
          estado_anterior: 'EN_PRESTAMO',
          estado_nuevo: 'EN_REPARACION',
          motivo: `Devuelto dañado: ${DANO}`,
          folio: devolucion.folio,
        },
      ]);
    });
  });

  // -------------------------------------------------------------------------
  // Robo o extravío
  // -------------------------------------------------------------------------

  describe('robo o extravío', () => {
    let folio: string;
    const fecha = hoyEnHermosillo();

    it('responde 404 a otro campus y no toca el préstamo', async () => {
      const res = await post(centro.token, `/prestamos/${robado.prestamoId}/robo-extravio`, {
        declaracion: DECLARACION,
      }).expect(404);

      expect(res.body).toMatchObject({ codigo: 'PRESTAMO_NO_EXISTE' });
      expect(await estadoDelPrestamo(robado)).toBe('ACTIVO');
    });

    it('genera el folio ROB- y deja préstamo y activo en ROBO_EXTRAVIO', async () => {
      const res = await responder(
        201,
        post(nainari.token, `/prestamos/${robado.prestamoId}/robo-extravio`, {
          declaracion: `  ${DECLARACION}  `,
          tipo: 'ROBO',
          fechaIncidente: fecha,
          lugar: LUGAR,
        }),
      );
      folio = (res.body as { folio: string }).folio;

      expect(folio).toMatch(FOLIO_ROB);
      expect(await estadoDelPrestamo(robado)).toBe('ROBO_EXTRAVIO');
      expect(await datosNainari.estadoDe(robado.activo)).toBe('ROBO_EXTRAVIO');
    });

    it('el detalle incluye el reporte con la declaración recortada', async () => {
      const res = await detalle(robado.prestamoId);

      expect(res).toMatchObject({
        id: robado.prestamoId,
        estado: 'ROBO_EXTRAVIO',
        devolucion: null,
        reporteRobo: {
          folio,
          declaracion: DECLARACION,
          reportadoEn: expect.any(String),
          tipo: 'ROBO',
          fechaIncidente: fecha,
          horaIncidente: null,
          lugar: LUGAR,
        },
      });
    });

    it('deja el paso a ROBO_EXTRAVIO en el historial de estados con el folio ROB-', async () => {
      expect(await historialTrasPrestamo(robado.activo)).toEqual([
        {
          estado_anterior: 'EN_PRESTAMO',
          estado_nuevo: 'ROBO_EXTRAVIO',
          motivo: 'Reporte de robo',
          folio,
        },
      ]);
    });

    it('responde 409 PRESTAMO_CERRADO al devolverlo o reportarlo otra vez', async () => {
      const devolucion = await post(nainari.token, `/prestamos/${robado.prestamoId}/devolucion`, {
        ...FIRMAS_DEVOLUCION,
        condicion: 'BUEN_ESTADO',
      }).expect(409);
      expect(devolucion.body).toMatchObject({ codigo: 'PRESTAMO_CERRADO' });

      const reporte = await post(nainari.token, `/prestamos/${robado.prestamoId}/robo-extravio`, {
        declaracion: DECLARACION,
      }).expect(409);
      expect(reporte.body).toMatchObject({ codigo: 'PRESTAMO_CERRADO' });
    });
  });
});
