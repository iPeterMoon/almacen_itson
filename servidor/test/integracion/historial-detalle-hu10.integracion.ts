// Pruebas de integración API + base de la HU10 (historial y detalle de préstamos).
// Nada se simula: la petición recorre la API completa, inicia sesión en Supabase Auth,
// sube firmas y ejecuta las funciones de PostgreSQL de la base de pruebas.
//
// Correr con: npm run test:integracion -- historial-detalle-hu10.integracion.ts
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

const MOTIVO = 'Prueba de integración HU10';

// El nombre se guarda con acentos; la búsqueda debe encontrarlo sin ellos.
function sinAcentos(texto: string): string {
  return texto.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
}

interface Sesion {
  token: string;
  campusId: number;
}

interface Trabajador {
  id: number;
  nombre: string;
}

interface BoletaCreada {
  boletaId: number;
  folio: string;
}

interface FilaHistorial {
  id: number;
  folio: string;
  codigo: string;
  herramienta: string;
  custodio: string;
  seguimiento: string;
  cumplimiento: string;
  devueltoEn: string | null;
}

interface RespuestaHistorial {
  datos: FilaHistorial[];
  total: number;
}

interface RespuestaDetalle {
  id: number;
  folio: string;
  boletaFolio: string | null;
  campusId: number;
  estado: string;
  seguimiento: string;
  cumplimiento: string;
  activo: {
    id: number;
    codigo: string;
    nombre: string;
    modelo: string;
    numeroSerie: string;
  };
  solicitante: {
    trabajadorId: number | null;
    nombre: string;
  };
  prestadoEn: string;
  fechaPrevista: string;
  devueltoEn: string | null;
  devolucion: { folio: string; diasRetraso: number } | null;
  reporteRobo: { folio: string; declaracion: string; reportadoEn: string } | null;
}

describe('HU10: historial y detalle de préstamos (API + base de pruebas)', () => {
  let app: INestApplication;
  let nainari: Sesion;
  let centro: Sesion;
  let datosNainari: DatosDePrueba;
  let datosCentro: DatosDePrueba;
  let firmasNainari: Firmas | undefined;
  let firmasCentro: Firmas | undefined;
  let solicitante: Trabajador;
  let activo: ActivoDePrueba;
  let boleta: BoletaCreada;
  let prestamoId: number;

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

    const resTrabajadores = await responder(200, get(nainari.token, '/trabajadores?limite=50'));
    const trabajadores = (resTrabajadores.body as { datos: Trabajador[] }).datos;
    const idsConVencido = await datosNainari.trabajadoresConVencido();
    // La prueba de acentos necesita un primer nombre con diacríticos. Se prefiere
    // uno sin préstamos vencidos, pero un vencido no bloquea crear la boleta.
    const conNombreAcentuado = trabajadores.filter(
      (t) => sinAcentos(t.nombre.split(' ')[0]) !== t.nombre.split(' ')[0],
    );
    const sinVencido =
      conNombreAcentuado.find((t) => !idsConVencido.includes(t.id)) ?? conNombreAcentuado[0];
    if (!sinVencido) throw new Error('No hay un trabajador con acentos en el nombre en Náinari.');
    solicitante = sinVencido;

    activo = await datosNainari.crearActivo('Taladro HU10');
    const resBoleta = await responder(
      201,
      post(nainari.token, '/boletas', {
        trabajadorId: solicitante.id,
        numeroSolicitud: datosNainari.etiqueta,
        herramientas: [{ activoId: activo.id, diasPrestamo: 3 }],
        firmaRecibe: firmasNainari.recibe,
        firmaEntrega: firmasNainari.entrega,
      }),
    );
    boleta = extraerBoletaCreada(resBoleta.body);

    const prestamos = await datosNainari.prestamosDe(activo);
    const prestamo = prestamos.find((fila) => fila.estado === 'ACTIVO');
    if (!prestamo || prestamo.prestamo_id === null) {
      throw new Error(`No se creó el préstamo de ${activo.codigo}.`);
    }
    prestamoId = Number(prestamo.prestamo_id);
  });

  afterAll(async () => {
    const tareas: Promise<void>[] = [];
    if (datosNainari && firmasNainari) tareas.push(datosNainari.limpiar(firmasNainari));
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

  function extraerBoletaCreada(cuerpo: unknown): BoletaCreada {
    const datos = cuerpo as { boletaId: number | string; folio: string };
    return { boletaId: Number(datos.boletaId), folio: datos.folio };
  }

  async function historial(token: string, consulta: string): Promise<RespuestaHistorial> {
    const res = await responder(200, get(token, `/prestamos/historial?${consulta}`));
    return res.body as RespuestaHistorial;
  }

  async function detalle(token: string, id: number): Promise<RespuestaDetalle> {
    const res = await responder(200, get(token, `/prestamos/${id}`));
    return res.body as RespuestaDetalle;
  }

  // -------------------------------------------------------------------------
  // Historial
  // -------------------------------------------------------------------------

  describe('historial', () => {
    it('busca por código del activo y devuelve el préstamo con su cumplimiento', async () => {
      const res = await historial(nainari.token, `q=${encodeURIComponent(activo.codigo)}`);

      expect(res.total).toBeGreaterThanOrEqual(1);
      expect(res.datos).toContainEqual(
        expect.objectContaining({
          id: prestamoId,
          codigo: activo.codigo,
          folio: expect.stringMatching(/^PRE-\d{4}-\d+$/),
          custodio: solicitante.nombre,
          seguimiento: 'VIGENTE',
          cumplimiento: 'VIGENTE',
          devueltoEn: null,
        }),
      );
    });

    it('busca por nombre de la herramienta, sin distinguir mayúsculas', async () => {
      const res = await historial(nainari.token, 'q=taladro%20hu10&porPagina=50');

      expect(res.datos).toContainEqual(
        expect.objectContaining({
          id: prestamoId,
          herramienta: expect.stringContaining('Taladro'),
        }),
      );
    });

    it('busca por el custodio sin exigir acentos', async () => {
      const primerNombre = solicitante.nombre.split(' ')[0];
      const sinAcento = sinAcentos(primerNombre);
      expect(sinAcento).not.toBe(primerNombre);

      const res = await historial(nainari.token, `q=${encodeURIComponent(sinAcento)}&porPagina=50`);

      expect(res.datos).toContainEqual(expect.objectContaining({ id: prestamoId }));
    });

    it('aísla el historial por campus', async () => {
      const res = await historial(centro.token, `q=${encodeURIComponent(activo.codigo)}`);

      expect(res.total).toBe(0);
      expect(res.datos).toEqual([]);
    });
  });

  // -------------------------------------------------------------------------
  // Detalle
  // -------------------------------------------------------------------------

  describe('detalle', () => {
    it('devuelve el activo, el solicitante y las fechas del préstamo activo', async () => {
      const res = await detalle(nainari.token, prestamoId);

      expect(res).toMatchObject({
        id: prestamoId,
        folio: expect.stringMatching(/^PRE-\d{4}-\d+$/),
        boletaFolio: boleta.folio,
        campusId: nainari.campusId,
        estado: 'ACTIVO',
        seguimiento: 'VIGENTE',
        cumplimiento: 'VIGENTE',
        activo: {
          id: activo.id,
          codigo: activo.codigo,
          nombre: expect.stringContaining('Taladro HU10'),
          modelo: 'Prueba',
          numeroSerie: `SN-${activo.codigo}`,
        },
        solicitante: { trabajadorId: solicitante.id, nombre: solicitante.nombre },
        devolucion: null,
        reporteRobo: null,
      });
      expect(res.prestadoEn).toEqual(expect.any(String));
      expect(res.fechaPrevista).toEqual(expect.any(String));
    });

    it('responde 404 a otro campus', async () => {
      const res = await get(centro.token, `/prestamos/${prestamoId}`).expect(404);

      expect(res.body).toMatchObject({ codigo: 'PRESTAMO_NO_EXISTE' });
    });

    it('después de devolverlo incluye la devolución y el cumplimiento a tiempo', async () => {
      const cliente = app.get(SupabaseService).clienteDeUsuario(nainari.token);
      const { error } = await cliente.rpc('registrar_devolucion', {
        p_prestamo_id: prestamoId,
        p_condicion: 'BUEN_ESTADO',
        p_firma_entrega: firmasNainari!.entrega,
        p_firma_recibe: firmasNainari!.recibe,
        p_observaciones: MOTIVO,
      });
      if (error) throw new Error(`Devolución de ${activo.codigo}: ${error.message}`);

      const res = await detalle(nainari.token, prestamoId);

      expect(res).toMatchObject({
        id: prestamoId,
        estado: 'DEVUELTO',
        seguimiento: 'DEVUELTO',
        cumplimiento: 'A_TIEMPO',
        devolucion: {
          folio: expect.stringMatching(/^DEV-\d{4}-\d+$/),
          diasRetraso: 0,
        },
        reporteRobo: null,
      });
      expect(res.devueltoEn).toEqual(expect.any(String));

      const enHistorial = await historial(nainari.token, `q=${encodeURIComponent(activo.codigo)}`);
      expect(enHistorial.datos).toContainEqual(
        expect.objectContaining({
          id: prestamoId,
          seguimiento: 'DEVUELTO',
          cumplimiento: 'A_TIEMPO',
          devueltoEn: expect.any(String),
        }),
      );
    });
  });
});
