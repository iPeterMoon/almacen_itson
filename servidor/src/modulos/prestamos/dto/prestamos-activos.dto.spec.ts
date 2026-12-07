import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { PrestamosActivosDto } from './prestamos-activos.dto';

// Simula el ValidationPipe global: transforma el query string y lo valida,
// rechazando parámetros que el DTO no declara.
async function validar(consulta: Record<string, unknown>) {
  const dto = plainToInstance(PrestamosActivosDto, consulta);
  const errores = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  return { dto, campos: errores.map((e) => e.property).sort() };
}

// HU9 · Búsqueda de GET /prestamos/activos. Hereda las reglas del historial.
describe('PrestamosActivosDto', () => {
  it('acepta la consulta sin parámetros', async () => {
    expect((await validar({})).campos).toEqual([]);
  });

  it('acepta un código, un solicitante y una paginación válidos', async () => {
    const { dto, campos } = await validar({ q: '  TAL-001  ', pagina: '2', porPagina: '20' });

    expect(campos).toEqual([]);
    expect(dto.q).toBe('TAL-001');
    expect(dto.pagina).toBe(2);
    expect(dto.porPagina).toBe(20);
    expect((await validar({ q: 'Pérez' })).campos).toEqual([]);
  });

  it('rechaza textos cortos, largos o con comodines', async () => {
    for (const q of ['a', 'a'.repeat(101), 'taladro%', 'taladro,']) {
      expect((await validar({ q })).campos).toEqual(['q']);
    }
  });

  it('rechaza pagina y porPagina fuera de rango', async () => {
    expect((await validar({ pagina: '0' })).campos).toEqual(['pagina']);
    expect((await validar({ porPagina: '51' })).campos).toEqual(['porPagina']);
  });

  it('rechaza los filtros del panel: aquí siempre son todos los activos', async () => {
    expect((await validar({ estado: 'VENCIDO' })).campos).toEqual(['estado']);
    expect((await validar({ trabajadorId: '15' })).campos).toEqual(['trabajadorId']);
  });
});
