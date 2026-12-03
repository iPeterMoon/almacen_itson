// Pruebas de integración de la exportación de préstamos a Excel (HU10, AI-112).
// Pasan por las guardias, el ValidationPipe, el controlador, el servicio real y el
// filtro de errores. Solo se reemplaza Supabase por la base falsa.
import { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import ExcelJS from 'exceljs';
import request from 'supertest';
import { AppModule } from '../src/app.module';
import { UsuarioSesionRepository } from '../src/comun/autenticacion/usuario-sesion.repository';
import { Rol } from '../src/comun/tipos/usuario-autenticado';
import { configurarApp } from '../src/configurar-app';
import { SupabaseService } from '../src/supabase/supabase.service';
import { crearBaseFalsa, ok } from './apoyo/base-falsa';

const RUTA = '/api/v1/prestamos/exportar';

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
  total_resultados: 1200,
};

describe('Préstamos, exportación a Excel (e2e)', () => {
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
    base.funcion('buscar_prestamos', () => ok([FILA]));
  });

  const http = () => request(app.getHttpServer() as Parameters<typeof request>[0]);
  const autenticado = () => ({ Authorization: 'Bearer valido' });

  describe('GET /api/v1/prestamos/exportar', () => {
    it('descarga el .xlsx del panel con sus cabeceras y solo los préstamos activos', async () => {
      const res = await http()
        .get(RUTA)
        .responseType('blob')
        .query({ vista: 'panel', estado: 'VENCIDO', trabajadorId: '15' })
        .set(autenticado())
        .expect(200);

      expect(res.headers['content-type']).toContain('spreadsheetml.sheet');
      expect(res.headers['content-disposition']).toMatch(
        /^attachment; filename="prestamos-\d{4}-\d{2}-\d{2}\.xlsx"$/,
      );
      expect(res.headers['x-total-resultados']).toBe('1200');
      // Sin paginar: una sola llamada con el tope y desde la primera fila.
      expect(base.rpc).toHaveBeenCalledTimes(1);
      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: ['VENCIDO'],
        p_trabajador_id: 15,
        p_limite: 1000,
        p_desplazar: 0,
      });
      expect(base.supabase.clienteDeUsuario).toHaveBeenCalledWith('valido');

      const libro = new ExcelJS.Workbook();
      await libro.xlsx.load(res.body as ArrayBuffer);
      const hoja = libro.getWorksheet('Préstamos');
      expect(hoja).toBeDefined();
      expect(hoja!.rowCount).toBe(2);
      const fila = (numero: number) =>
        Array.from({ length: 10 }, (_, i) => hoja!.getCell(numero, i + 1).text);
      expect(fila(1)).toEqual([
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
      ]);
      expect(fila(2)).toEqual([
        'TAL-001',
        'Taladro inalámbrico',
        'DCD771',
        'SN-TAL-001',
        'Juan Pérez Soto',
        '2026-11-25 09:00',
        '2026-11-30 09:00',
        '',
        'Vencido',
        '2',
      ]);
    });

    it('el historial sin estado envía el texto y deja que la RPC incluya todos los estados', async () => {
      await http()
        .get(RUTA)
        .responseType('blob')
        .query({ vista: 'historial', q: '  taladro ' })
        .set(autenticado())
        .expect(200);

      expect(base.rpc).toHaveBeenCalledWith('buscar_prestamos', {
        p_seguimientos: undefined,
        p_trabajador_id: undefined,
        p_limite: 1000,
        p_desplazar: 0,
        p_texto: 'taladro',
      });
    });

    it('el panel sin estado pide los tres seguimientos activos', async () => {
      await http().get(RUTA).responseType('blob').query({ vista: 'panel' }).set(autenticado());

      expect(base.rpc).toHaveBeenCalledWith(
        'buscar_prestamos',
        expect.objectContaining({ p_seguimientos: ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'] }),
      );
    });

    it('responde 400 sin vista o con un filtro inválido y no llama a la base', async () => {
      for (const query of [
        {},
        { estado: 'VENCIDO' },
        { vista: 'todos' },
        { vista: 'panel', estado: 'DEVUELTO' },
        { vista: 'panel', trabajadorId: 'abc' },
        { vista: 'historial', q: 'a' },
        { vista: 'historial', pagina: '2' },
      ]) {
        const res = await http().get(RUTA).query(query).set(autenticado()).expect(400);
        expect(res.body).toMatchObject({ codigo: 'PETICION_INVALIDA' });
      }
      expect(base.rpc).not.toHaveBeenCalled();
    });

    it('responde 401 sin token y no llama a la base', async () => {
      const res = await http().get(RUTA).query({ vista: 'panel' }).expect(401);

      expect(res.body).toMatchObject({ codigo: 'NO_AUTENTICADO' });
      expect(base.supabase.clienteDeUsuario).not.toHaveBeenCalled();
    });
  });
});
