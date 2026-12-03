import ExcelJS from 'exceljs';
import { SupabaseService } from '../../supabase/supabase.service';
import { ExportarPrestamosDto } from './dto/exportar-prestamos.dto';
import {
  CABECERAS_EXPORTACION_PRESTAMOS,
  LIMITE_EXPORTACION_PRESTAMOS,
  PrestamosService,
} from './prestamos.service';

// Filas con la forma en que la RPC buscar_prestamos devuelve los préstamos.
const VENCIDO = {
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
  total_resultados: 1500,
};
const VIGENTE = {
  ...VENCIDO,
  prestamo_id: 41,
  codigo: 'ESC-002',
  seguimiento: 'VIGENTE',
  dias_restantes: 3,
  dias_retraso: null,
};
const DEVUELTO = {
  ...VENCIDO,
  prestamo_id: 42,
  codigo: 'PUL-003',
  seguimiento: 'DEVUELTO',
  devuelto_en: '2026-12-01T02:30:00.000Z',
  dias_retraso: 0,
  condicion: 'BUEN_ESTADO',
};

function crear(respuesta: { data: unknown; error: { message: string } | null }) {
  const rpc = jest.fn().mockResolvedValue(respuesta);
  const clienteDeUsuario = jest.fn(() => ({ rpc }));
  const supabase = { clienteDeUsuario } as unknown as SupabaseService;
  return { rpc, clienteDeUsuario, servicio: new PrestamosService(supabase) };
}

async function leer(archivo: Buffer) {
  const libro = new ExcelJS.Workbook();
  await libro.xlsx.load(archivo as unknown as ArrayBuffer);
  const hoja = libro.worksheets[0];
  const filas: unknown[][] = [];
  hoja.eachRow((fila) => filas.push((fila.values as unknown[]).slice(1)));
  return { hoja, filas };
}

const dto = (filtros: Partial<ExportarPrestamosDto>) => filtros as ExportarPrestamosDto;

// AI-112 · Exportación de préstamos a Excel.
describe('PrestamosService.exportar', () => {
  it('desde el panel sin estado pide solo los tres seguimientos activos, sin paginar', async () => {
    const { servicio, rpc, clienteDeUsuario } = crear({ data: [], error: null });

    await servicio.exportar('token-usuario', dto({ vista: 'panel' }));

    expect(clienteDeUsuario).toHaveBeenCalledWith('token-usuario');
    expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
      p_seguimientos: ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO'],
      p_trabajador_id: undefined,
      p_limite: LIMITE_EXPORTACION_PRESTAMOS,
      p_desplazar: 0,
    });
  });

  it('desde el historial sin estado no envía seguimientos: la RPC incluye todos', async () => {
    const { servicio, rpc } = crear({ data: [], error: null });

    await servicio.exportar('token', dto({ vista: 'historial', q: 'taladro' }));

    expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
      p_seguimientos: undefined,
      p_trabajador_id: undefined,
      p_limite: LIMITE_EXPORTACION_PRESTAMOS,
      p_desplazar: 0,
      p_texto: 'taladro',
    });
  });

  it('envía el estado, el custodio y el texto en cualquier vista', async () => {
    const { servicio, rpc } = crear({ data: [], error: null });

    await servicio.exportar(
      'token',
      dto({ vista: 'historial', estado: 'VENCIDO', trabajadorId: 15, q: 'hidro' }),
    );

    expect(rpc).toHaveBeenCalledWith('buscar_prestamos', {
      p_seguimientos: ['VENCIDO'],
      p_trabajador_id: 15,
      p_limite: LIMITE_EXPORTACION_PRESTAMOS,
      p_desplazar: 0,
      p_texto: 'hidro',
    });
  });

  it('escribe una fila por préstamo con fechas de Hermosillo y el estado en español', async () => {
    const { servicio } = crear({ data: [VENCIDO, VIGENTE, DEVUELTO], error: null });

    const { archivo, total } = await servicio.exportar('token', dto({ vista: 'historial' }));
    const { hoja, filas } = await leer(archivo);

    expect(hoja.name).toBe('Préstamos');
    expect(filas[0]).toEqual([...CABECERAS_EXPORTACION_PRESTAMOS]);
    expect(filas[1]).toEqual([
      'TAL-001',
      'Taladro inalámbrico',
      'DCD771',
      'SN-TAL-001',
      'Juan Pérez Soto',
      '2026-11-25 09:00',
      '2026-11-30 09:00',
      '',
      'Vencido',
      2,
    ]);
    // Un préstamo vigente no tiene devolución ni retraso.
    expect(filas[2].slice(7)).toEqual(['', 'Vigente', '']);
    // Uno devuelto a tiempo muestra su fecha de devolución y 0 días de retraso.
    expect(filas[3].slice(7)).toEqual(['2026-11-30 19:30', 'Devuelto', 0]);
    expect(filas).toHaveLength(4);
    // El total es el de la RPC (puede pasar del tope), no las filas del archivo.
    expect(total).toBe(1500);
  });

  it('muestra en español los cinco seguimientos', async () => {
    const seguimientos = ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO', 'DEVUELTO', 'ROBO_EXTRAVIO'];
    const { servicio } = crear({
      data: seguimientos.map((seguimiento) => ({ ...VENCIDO, seguimiento })),
      error: null,
    });

    const { filas } = await leer(
      (await servicio.exportar('token', dto({ vista: 'historial' }))).archivo,
    );

    expect(filas.slice(1).map((fila) => fila[8])).toEqual([
      'Vigente',
      'Próximo a vencer',
      'Vencido',
      'Devuelto',
      'Robo o extravío',
    ]);
  });

  it('sin coincidencias devuelve el archivo solo con la cabecera y total 0', async () => {
    const { servicio } = crear({ data: [], error: null });

    const { archivo, total } = await servicio.exportar('token', dto({ vista: 'panel' }));

    expect((await leer(archivo)).filas).toEqual([[...CABECERAS_EXPORTACION_PRESTAMOS]]);
    expect(total).toBe(0);
  });

  it('propaga un error de negocio de la RPC', async () => {
    const { servicio } = crear({ data: null, error: { message: 'SIN_PERMISO: No hay sesión.' } });

    await expect(servicio.exportar('token', dto({ vista: 'panel' }))).rejects.toMatchObject({
      codigo: 'SIN_PERMISO',
      message: 'No hay sesión.',
    });
  });
});
