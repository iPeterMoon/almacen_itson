import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { ExportarPrestamosDto } from './exportar-prestamos.dto';

// Simula el ValidationPipe global: transforma el query string y lo valida,
// rechazando parámetros que el DTO no declara.
async function validar(consulta: Record<string, unknown>) {
  const dto = plainToInstance(ExportarPrestamosDto, consulta);
  const errores = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  return { dto, campos: errores.map((e) => e.property).sort() };
}

// AI-112 · Filtros de GET /prestamos/exportar.
describe('ExportarPrestamosDto', () => {
  it('acepta las dos vistas sin más filtros', async () => {
    expect((await validar({ vista: 'panel' })).campos).toEqual([]);
    expect((await validar({ vista: 'historial' })).campos).toEqual([]);
  });

  it('exige la vista', async () => {
    expect((await validar({})).campos).toEqual(['vista']);
    expect((await validar({ estado: 'VENCIDO' })).campos).toEqual(['vista']);
  });

  it('rechaza una vista desconocida', async () => {
    for (const vista of ['PANEL', 'activos', '']) {
      expect((await validar({ vista })).campos).toEqual(['vista']);
    }
  });

  it('acepta los mismos estados que el panel', async () => {
    for (const estado of ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO']) {
      expect((await validar({ vista: 'panel', estado })).campos).toEqual([]);
    }
  });

  it('rechaza estados cerrados o desconocidos', async () => {
    for (const estado of ['DEVUELTO', 'ROBO_EXTRAVIO', 'ACTIVO', 'vencido', '']) {
      expect((await validar({ vista: 'panel', estado })).campos).toEqual(['estado']);
    }
  });

  it('convierte trabajadorId de texto a número', async () => {
    const { dto, campos } = await validar({ vista: 'panel', trabajadorId: '15' });
    expect(campos).toEqual([]);
    expect(dto.trabajadorId).toBe(15);
  });

  it('rechaza un trabajadorId no entero o menor que 1', async () => {
    for (const trabajadorId of ['0', '-3', '1.5', 'abc']) {
      expect((await validar({ vista: 'panel', trabajadorId })).campos).toEqual(['trabajadorId']);
    }
  });

  it('recorta q y trata el texto vacío como sin filtro', async () => {
    expect((await validar({ vista: 'historial', q: '  taladro  ' })).dto.q).toBe('taladro');
    const vacio = await validar({ vista: 'historial', q: '   ' });
    expect(vacio.campos).toEqual([]);
    expect(vacio.dto.q).toBeUndefined();
  });

  it('rechaza q muy corto, muy largo o con signos no permitidos', async () => {
    for (const q of ['a', 'x'.repeat(101), 'taladro%', 'act_7']) {
      expect((await validar({ vista: 'historial', q })).campos).toEqual(['q']);
    }
  });

  it('permite combinar los filtros', async () => {
    const consulta = { vista: 'historial', estado: 'VENCIDO', trabajadorId: '15', q: 'hidro' };
    expect((await validar(consulta)).campos).toEqual([]);
  });

  it('rechaza parámetros de paginación: se exporta sin páginas', async () => {
    expect((await validar({ vista: 'panel', pagina: '2' })).campos).toEqual(['pagina']);
    expect((await validar({ vista: 'panel', porPagina: '20' })).campos).toEqual(['porPagina']);
  });
});
