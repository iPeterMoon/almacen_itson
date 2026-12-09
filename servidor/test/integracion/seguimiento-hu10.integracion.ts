// Pruebas de integración API + base de la HU10 (AI-120): panel de préstamos activos,
// historial con búsqueda, detalle, exportación a Excel y avisos de vencidos, con un
// préstamo vigente, uno próximo a vencer y uno vencido.
//
// Nada se simula: la petición recorre la API completa, inicia sesión en Supabase Auth,
// sube firmas y ejecuta las funciones de PostgreSQL de la base de pruebas. El vigente
// (5 días) y el próximo a vencer (1 día) se crean con una boleta; la API no permite
// fechar un préstamo en el pasado, así que el vencido es uno que ya existe en Náinari.
// Los estados y días a nivel SQL (vence hoy, venció ayer a las 23:59, etc.) se prueban
// en supabase/pruebas/probar.py; aquí se comprueba que la API los entrega igual.
//
// Correr con: npm run test:integracion -- seguimiento-hu10.integracion.ts
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import ExcelJS from 'exceljs';
import request from 'supertest';
import { AppModule } from '../../src/app.module';
import { fechaHoraHermosillo } from '../../src/comun/excel/libro-excel';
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

const UN_DIA_MS = 24 * 60 * 60 * 1000;

const CABECERAS_EXCEL = [
  'código',
  'equipo',
  'modelo',
  'serie',
  'solicitante',
  'fecha de préstamo',
  'fecha prevista',
  'fecha de devolución',
  'estado',
  'días de retraso',
];

interface Sesion {
  token: string;
  campusId: number;
}

interface Trabajador {
  id: number;
  nombre: string;
}

interface PrestamoDePrueba {
  id: number;
  activo: ActivoDePrueba;
}

interface PrestamoVencido {
  id: number;
  codigo: string;
  trabajadorId: number | null;
}

interface FilaPanel {
  id: number;
  folio: string;
  trabajadorId: number | null;
  custodio: string;
  herramienta: string;
  codigo: string;
  prestadoEn: string;
  fechaPrevista: string;
  seguimiento: string;
  diasRestantes: number | null;
  diasRetraso: number | null;
}

interface RespuestaPanel {
  datos: FilaPanel[];
  total: number;
  pagina: number;
  porPagina: number;
  conteos: { VIGENTE: number; PROXIMO_A_VENCER: number; VENCIDO: number };
}

interface FilaHistorial extends FilaPanel {
  devueltoEn: string | null;
  cumplimiento: string;
}

interface RespuestaHistorial {
  datos: FilaHistorial[];
  total: number;
}

interface Notificacion {
  id: number;
  tipo: string;
  titulo: string;
  mensaje: string;
  referenciaTipo: string;
  referenciaId: number;
  fechaAviso: string;
  leidaEn: string | null;
}

interface RespuestaNotificaciones {
  notificaciones: Notificacion[];
  noLeidas: number;
}

interface Excel {
  cabeceras: string[];
  filas: string[][];
  total: number;
}

// Fecha de hoy en Hermosillo (AAAA-MM-DD), como la guarda fecha_aviso.
function hoyEnHermosillo(): string {
  return new Intl.DateTimeFormat('sv-SE', { timeZone: 'America/Hermosillo' }).format(new Date());
}

describe('HU10: panel, historial, detalle, Excel y avisos de vencidos (API + base de pruebas)', () => {
  let app: INestApplication;
  let nainari: Sesion;
  let centro: Sesion;
  let datosNainari: DatosDePrueba;
  let firmas: Firmas | undefined;
  let solicitante: Trabajador;
  let vigente: PrestamoDePrueba;
  let proximo: PrestamoDePrueba;
  let vencido: PrestamoVencido;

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

    firmas = {
      recibe: await subirFirma(nainari.token, 'RECIBE'),
      entrega: await subirFirma(nainari.token, 'ENTREGA'),
    };
    await datosNainari.limpiarRestos(firmas);

    vencido = await datosNainari.prestamoVencido();

    // Un solicitante sin vencidos, para que la boleta no lleve alertas.
    const resTrabajadores = await responder(200, get(nainari.token, '/trabajadores?limite=50'));
    const trabajadores = (resTrabajadores.body as { datos: Trabajador[] }).datos;
    const idsConVencido = await datosNainari.trabajadoresConVencido();
    const sinVencido = trabajadores.find((t) => !idsConVencido.includes(t.id));
    if (!sinVencido) throw new Error('No hay un trabajador sin préstamos vencidos en Náinari.');
    solicitante = sinVencido;

    const activoVigente = await datosNainari.crearActivo('Rotomartillo HU10');
    const activoProximo = await datosNainari.crearActivo('Esmeriladora HU10');
    await responder(
      201,
      post(nainari.token, '/boletas', {
        trabajadorId: solicitante.id,
        numeroSolicitud: datosNainari.etiqueta,
        herramientas: [
          { activoId: activoVigente.id, diasPrestamo: 5 },
          { activoId: activoProximo.id, diasPrestamo: 1 },
        ],
        firmaRecibe: firmas.recibe,
        firmaEntrega: firmas.entrega,
      }),
    );
    vigente = { id: await prestamoActivoDe(activoVigente), activo: activoVigente };
    proximo = { id: await prestamoActivoDe(activoProximo), activo: activoProximo };
  });

  afterAll(async () => {
    // Sin firmas la preparación falló antes de crear activos: no hay nada que limpiar.
    const limpiezas = await Promise.allSettled(firmas ? [datosNainari.limpiar(firmas)] : []);
    await app?.close();
    const fallos = limpiezas.flatMap((l) => (l.status === 'rejected' ? [String(l.reason)] : []));
    if (fallos.length > 0) throw new Error(fallos.join('\n'));
  });

  // -------------------------------------------------------------------------
  // Peticiones a la API
  // -------------------------------------------------------------------------

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);

  const get = (token: string, ruta: string) =>
    http().get(`/api/v1${ruta}`).set('Authorization', `Bearer ${token}`);

  const post = (token: string, ruta: string, cuerpo: object) =>
    http().post(`/api/v1${ruta}`).set('Authorization', `Bearer ${token}`).send(cuerpo);

  const patch = (token: string, ruta: string, cuerpo: object) =>
    http().patch(`/api/v1${ruta}`).set('Authorization', `Bearer ${token}`).send(cuerpo);

  // Como .expect(estado), pero si no coincide muestra qué contestó la API.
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

  async function prestamoActivoDe(activo: ActivoDePrueba): Promise<number> {
    const prestamo = (await datosNainari.prestamosDe(activo)).find((p) => p.estado === 'ACTIVO');
    if (!prestamo || prestamo.prestamo_id === null) {
      throw new Error(`No se creó el préstamo de ${activo.codigo}.`);
    }
    return Number(prestamo.prestamo_id);
  }

  const consulta = (parametros: Record<string, string | number>) =>
    new URLSearchParams(
      Object.entries(parametros).map(([clave, valor]) => [clave, String(valor)]),
    ).toString();

  async function panel(
    token: string,
    parametros: Record<string, string | number>,
  ): Promise<RespuestaPanel> {
    const res = await responder(200, get(token, `/prestamos?${consulta(parametros)}`));
    return res.body as RespuestaPanel;
  }

  async function historial(
    token: string,
    parametros: Record<string, string | number>,
  ): Promise<RespuestaHistorial> {
    const res = await responder(200, get(token, `/prestamos/historial?${consulta(parametros)}`));
    return res.body as RespuestaHistorial;
  }

  async function detalle(id: number) {
    const res = await responder(200, get(nainari.token, `/prestamos/${id}`));
    return res.body as FilaPanel & { diasPrestamo: number; estado: string; cumplimiento: string };
  }

  async function notificaciones(token: string): Promise<RespuestaNotificaciones> {
    const res = await responder(200, get(token, '/notificaciones'));
    return res.body as RespuestaNotificaciones;
  }

  // Descarga el .xlsx y lo lee como texto, igual que lo vería el usuario en Excel.
  async function exportar(parametros: Record<string, string | number>): Promise<Excel> {
    const res = await responder(
      200,
      get(nainari.token, `/prestamos/exportar?${consulta(parametros)}`).responseType('blob'),
    );
    expect(res.headers['content-type']).toContain('spreadsheetml.sheet');
    expect(res.headers['content-disposition']).toMatch(
      /^attachment; filename="prestamos-\d{4}-\d{2}-\d{2}\.xlsx"$/,
    );

    const libro = new ExcelJS.Workbook();
    await libro.xlsx.load(res.body as ArrayBuffer);
    const hoja = libro.getWorksheet('Préstamos');
    if (!hoja) throw new Error('El archivo no tiene la hoja "Préstamos".');
    const fila = (numero: number) =>
      Array.from({ length: CABECERAS_EXCEL.length }, (_, i) => hoja.getCell(numero, i + 1).text);
    return {
      cabeceras: fila(1),
      filas: Array.from({ length: hoja.rowCount - 1 }, (_, i) => fila(i + 2)),
      total: Number(res.headers['x-total-resultados']),
    };
  }

  // Avisos del usuario guardados en la base para un préstamo, leídos o no. RLS solo
  // deja ver los propios.
  async function avisosGuardados(prestamoId: number) {
    const { data, error } = await app
      .get(SupabaseService)
      .clienteDeUsuario(nainari.token)
      .from('notificaciones')
      .select('id, fecha_aviso, leida_en')
      .eq('tipo', 'PRESTAMO_VENCIDO')
      .eq('referencia_id', prestamoId);
    if (error) throw new Error(`Avisos del préstamo ${prestamoId}: ${error.message}`);
    return data ?? [];
  }

  // -------------------------------------------------------------------------
  // Panel de préstamos activos
  // -------------------------------------------------------------------------

  describe('panel', () => {
    it('muestra el vigente y el próximo a vencer con sus días restantes y conteos', async () => {
      const res = await panel(nainari.token, { q: datosNainari.etiqueta });

      expect(res.total).toBe(2);
      expect(res.conteos).toEqual({ VIGENTE: 1, PROXIMO_A_VENCER: 1, VENCIDO: 0 });
      expect(res.datos).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            id: vigente.id,
            codigo: vigente.activo.codigo,
            folio: expect.stringMatching(/^PRE-\d{4}-\d+$/),
            trabajadorId: solicitante.id,
            custodio: solicitante.nombre,
            herramienta: 'Rotomartillo HU10',
            seguimiento: 'VIGENTE',
            diasRestantes: 5,
            diasRetraso: null,
          }),
          expect.objectContaining({
            id: proximo.id,
            codigo: proximo.activo.codigo,
            herramienta: 'Esmeriladora HU10',
            seguimiento: 'PROXIMO_A_VENCER',
            diasRestantes: 1,
            diasRetraso: null,
          }),
        ]),
      );
    });

    it('muestra el vencido con sus días de retraso', async () => {
      const res = await panel(nainari.token, { q: vencido.codigo, estado: 'VENCIDO' });

      const fila = res.datos.find((f) => f.id === vencido.id);
      expect(fila).toMatchObject({
        codigo: vencido.codigo,
        seguimiento: 'VENCIDO',
        diasRestantes: null,
        diasRetraso: expect.any(Number),
      });
      expect(fila!.diasRetraso).toBeGreaterThanOrEqual(0);
      expect(new Date(fila!.fechaPrevista).getTime()).toBeLessThan(Date.now());
    });

    it('filtra por estado sin cambiar los conteos de los indicadores', async () => {
      const res = await panel(nainari.token, {
        q: datosNainari.etiqueta,
        estado: 'PROXIMO_A_VENCER',
      });

      expect(res.total).toBe(1);
      expect(res.datos.map((f) => f.id)).toEqual([proximo.id]);
      expect(res.conteos).toEqual({ VIGENTE: 1, PROXIMO_A_VENCER: 1, VENCIDO: 0 });
    });

    it('filtra por custodio', async () => {
      const res = await panel(nainari.token, {
        q: datosNainari.etiqueta,
        trabajadorId: solicitante.id,
      });

      expect(res.datos.map((f) => f.id).sort()).toEqual([vigente.id, proximo.id].sort());
      expect(res.datos.every((f) => f.trabajadorId === solicitante.id)).toBe(true);
    });

    it('los indicadores de todo el campus cuentan los tres estados', async () => {
      const res = await panel(nainari.token, { porPagina: 1 });

      expect(res.conteos.VIGENTE).toBeGreaterThanOrEqual(1);
      expect(res.conteos.PROXIMO_A_VENCER).toBeGreaterThanOrEqual(1);
      expect(res.conteos.VENCIDO).toBeGreaterThanOrEqual(1);
      expect(res.total).toBe(
        res.conteos.VIGENTE + res.conteos.PROXIMO_A_VENCER + res.conteos.VENCIDO,
      );
    });

    it('otro campus no ve los préstamos de Náinari', async () => {
      const deEtiqueta = await panel(centro.token, { q: datosNainari.etiqueta });
      const deVencido = await panel(centro.token, { q: vencido.codigo });

      expect(deEtiqueta).toMatchObject({ total: 0, datos: [] });
      expect(deVencido.datos.map((f) => f.id)).not.toContain(vencido.id);
    });
  });

  // -------------------------------------------------------------------------
  // Historial con búsqueda
  // -------------------------------------------------------------------------

  describe('historial', () => {
    it('busca por código y entrega el cumplimiento de cada préstamo activo', async () => {
      const res = await historial(nainari.token, { q: datosNainari.etiqueta });

      expect(res.total).toBe(2);
      expect(res.datos).toEqual(
        expect.arrayContaining([
          expect.objectContaining({ id: vigente.id, cumplimiento: 'VIGENTE', devueltoEn: null }),
          expect.objectContaining({
            id: proximo.id,
            cumplimiento: 'PROXIMO_A_VENCER',
            devueltoEn: null,
          }),
        ]),
      );
    });

    it('busca por equipo sin distinguir mayúsculas ni acentos', async () => {
      const res = await historial(nainari.token, { q: 'ESMERILADORA hu10', porPagina: 50 });

      expect(res.datos.map((f) => f.id)).toContain(proximo.id);
      expect(res.datos.map((f) => f.id)).not.toContain(vigente.id);
    });

    it('incluye el vencido con sus días de retraso', async () => {
      const res = await historial(nainari.token, { q: vencido.codigo, porPagina: 50 });

      expect(res.datos).toContainEqual(
        expect.objectContaining({
          id: vencido.id,
          seguimiento: 'VENCIDO',
          cumplimiento: 'VENCIDO',
          diasRetraso: expect.any(Number),
        }),
      );
    });

    it('otro campus no encuentra nada', async () => {
      const res = await historial(centro.token, { q: datosNainari.etiqueta });

      expect(res).toMatchObject({ total: 0, datos: [] });
    });
  });

  // -------------------------------------------------------------------------
  // Detalle
  // -------------------------------------------------------------------------

  describe('detalle', () => {
    it('el próximo a vencer vence un día después de prestarse', async () => {
      const res = await detalle(proximo.id);

      expect(res).toMatchObject({
        id: proximo.id,
        estado: 'ACTIVO',
        seguimiento: 'PROXIMO_A_VENCER',
        cumplimiento: 'PROXIMO_A_VENCER',
        diasPrestamo: 1,
        diasRestantes: 1,
        diasRetraso: null,
      });
      const plazo = new Date(res.fechaPrevista).getTime() - new Date(res.prestadoEn).getTime();
      expect(plazo).toBe(UN_DIA_MS);
    });

    it('el vigente coincide con lo que muestra el panel', async () => {
      const res = await detalle(vigente.id);

      expect(res).toMatchObject({
        seguimiento: 'VIGENTE',
        cumplimiento: 'VIGENTE',
        diasPrestamo: 5,
        diasRestantes: 5,
        diasRetraso: null,
      });
    });

    it('el vencido trae los mismos días de retraso que el panel', async () => {
      const enPanel = (await panel(nainari.token, { q: vencido.codigo, estado: 'VENCIDO' })).datos;
      const res = await detalle(vencido.id);

      expect(res).toMatchObject({
        id: vencido.id,
        estado: 'ACTIVO',
        seguimiento: 'VENCIDO',
        cumplimiento: 'VENCIDO',
        diasRestantes: null,
        diasRetraso: enPanel.find((f) => f.id === vencido.id)?.diasRetraso,
      });
    });

    it('responde 404 a otro campus', async () => {
      const res = await get(centro.token, `/prestamos/${vencido.id}`).expect(404);

      expect(res.body).toMatchObject({ codigo: 'PRESTAMO_NO_EXISTE' });
    });
  });

  // -------------------------------------------------------------------------
  // Exportación a Excel
  // -------------------------------------------------------------------------

  describe('Excel', () => {
    it('exporta el panel filtrado con las fechas de Hermosillo y el estado en español', async () => {
      const filasPanel = (await panel(nainari.token, { q: datosNainari.etiqueta })).datos;
      const excel = await exportar({ vista: 'panel', q: datosNainari.etiqueta });

      expect(excel.cabeceras).toEqual(CABECERAS_EXCEL);
      expect(excel.total).toBe(2);
      expect(excel.filas).toHaveLength(2);
      for (const [prestamo, estado] of [
        [vigente, 'Vigente'],
        [proximo, 'Próximo a vencer'],
      ] as const) {
        const api = filasPanel.find((f) => f.id === prestamo.id)!;
        expect(excel.filas).toContainEqual([
          prestamo.activo.codigo,
          api.herramienta,
          'Prueba',
          `SN-${prestamo.activo.codigo}`,
          solicitante.nombre,
          fechaHoraHermosillo(api.prestadoEn),
          fechaHoraHermosillo(api.fechaPrevista),
          '',
          estado,
          '',
        ]);
      }
    });

    it('exporta solo los vencidos con sus días de retraso', async () => {
      const enPanel = await panel(nainari.token, { estado: 'VENCIDO', porPagina: 1 });
      const excel = await exportar({ vista: 'panel', estado: 'VENCIDO' });

      expect(excel.total).toBe(enPanel.conteos.VENCIDO);
      expect(excel.filas).toHaveLength(Math.min(excel.total, 1000));
      expect(excel.filas.every((f) => f[8] === 'Vencido' && /^\d+$/.test(f[9]))).toBe(true);
      expect(excel.filas.map((f) => f[0])).toContain(vencido.codigo);
      expect(excel.filas.map((f) => f[0])).not.toContain(vigente.activo.codigo);
    });
  });

  // -------------------------------------------------------------------------
  // Avisos de vencidos
  // -------------------------------------------------------------------------

  describe('avisos de vencidos', () => {
    it('al abrir crea un solo aviso de hoy por préstamo vencido y ninguno para los demás', async () => {
      const res = await notificaciones(nainari.token);
      // Abrir otra vez el mismo día no repite el aviso.
      await notificaciones(nainari.token);

      expect(res.noLeidas).toBe(res.notificaciones.length);
      const vencidos = res.notificaciones.filter((n) => n.tipo === 'PRESTAMO_VENCIDO');
      expect(vencidos.every((n) => n.referenciaTipo === 'prestamos')).toBe(true);
      const referidos = vencidos.map((n) => n.referenciaId);
      expect(referidos).not.toContain(vigente.id);
      expect(referidos).not.toContain(proximo.id);

      const deHoy = (await avisosGuardados(vencido.id)).filter(
        (a) => a.fecha_aviso === hoyEnHermosillo(),
      );
      expect(deHoy).toHaveLength(1);

      // Si sigue sin leer, el aviso dice qué herramienta es y cuántos días lleva.
      const aviso = vencidos.find((n) => n.referenciaId === vencido.id);
      if (aviso) {
        expect(aviso).toMatchObject({
          titulo: 'Préstamo vencido',
          fechaAviso: hoyEnHermosillo(),
          leidaEn: null,
          mensaje: expect.stringContaining(vencido.codigo),
        });
        expect(aviso.mensaje).toMatch(/\d+ día\(s\) de retraso$/);
      }
    });

    it('todos los avisos sin leer son de préstamos que el panel muestra como vencidos', async () => {
      const res = await notificaciones(nainari.token);
      const enPanel = await panel(nainari.token, { estado: 'VENCIDO', porPagina: 50 });

      const idsVencidos = enPanel.datos.map((f) => f.id);
      for (const aviso of res.notificaciones.filter((n) => n.tipo === 'PRESTAMO_VENCIDO')) {
        expect(idsVencidos).toContain(aviso.referenciaId);
      }
    });

    it('al marcarlo como leído desaparece y no vuelve a crearse el mismo día', async () => {
      const antes = await notificaciones(nainari.token);
      const aviso = antes.notificaciones.find((n) => n.referenciaId === vencido.id);

      if (aviso) {
        const res = await responder(
          200,
          patch(nainari.token, '/notificaciones/leidas', { id: aviso.id }),
        );
        expect(res.body).toEqual({ actualizadas: 1, noLeidas: antes.noLeidas - 1 });
      }

      const despues = await notificaciones(nainari.token);
      expect(despues.notificaciones.map((n) => n.referenciaId)).not.toContain(vencido.id);
      const deHoy = (await avisosGuardados(vencido.id)).filter(
        (a) => a.fecha_aviso === hoyEnHermosillo(),
      );
      expect(deHoy).toHaveLength(1);
      expect(deHoy[0].leida_en).not.toBeNull();
    });

    it('el almacenista de otro campus no recibe avisos de Náinari', async () => {
      const res = await notificaciones(centro.token);

      expect(res.notificaciones.map((n) => n.referenciaId)).not.toContain(vencido.id);
    });
  });

  // -------------------------------------------------------------------------
  // Después de la devolución (al final: cambia los datos de los demás casos)
  // -------------------------------------------------------------------------

  describe('después de devolver el vigente', () => {
    beforeAll(async () => {
      await responder(
        201,
        post(nainari.token, `/prestamos/${vigente.id}/devolucion`, {
          condicion: 'BUEN_ESTADO',
          observaciones: 'Prueba de integración HU10 (AI-120)',
          firmaEntrega: FIRMA_PNG,
          firmaRecibe: FIRMA_PNG,
        }),
      );
    });

    it('sale del panel y sigue en el historial como devuelto a tiempo', async () => {
      const enPanel = await panel(nainari.token, { q: datosNainari.etiqueta });
      const enHistorial = await historial(nainari.token, { q: datosNainari.etiqueta });

      expect(enPanel.datos.map((f) => f.id)).toEqual([proximo.id]);
      expect(enPanel.conteos).toEqual({ VIGENTE: 0, PROXIMO_A_VENCER: 1, VENCIDO: 0 });
      expect(enHistorial.datos).toContainEqual(
        expect.objectContaining({
          id: vigente.id,
          seguimiento: 'DEVUELTO',
          cumplimiento: 'A_TIEMPO',
          devueltoEn: expect.any(String),
        }),
      );
    });

    it('el Excel del panel ya no lo incluye y el del historial lo marca como devuelto', async () => {
      const delPanel = await exportar({ vista: 'panel', q: datosNainari.etiqueta });
      const delHistorial = await exportar({ vista: 'historial', q: datosNainari.etiqueta });

      expect(delPanel.total).toBe(1);
      expect(delPanel.filas.map((f) => f[0])).toEqual([proximo.activo.codigo]);

      expect(delHistorial.total).toBe(2);
      const fila = delHistorial.filas.find((f) => f[0] === vigente.activo.codigo);
      expect(fila?.[7]).toMatch(/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$/);
      expect(fila?.[8]).toBe('Devuelto');
      expect(fila?.[9]).toBe('0');
    });
  });
});
