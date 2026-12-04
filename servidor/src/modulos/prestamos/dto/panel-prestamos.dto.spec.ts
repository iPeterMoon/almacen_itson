import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { PanelPrestamosDto } from './panel-prestamos.dto';

// Simula el ValidationPipe global: transforma el query string y lo valida,
// rechazando parámetros que el DTO no declara.
async function validar(consulta: Record<string, unknown>) {
  const dto = plainToInstance(PanelPrestamosDto, consulta);
  const errores = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  return { dto, campos: errores.map((e) => e.property).sort() };
}

// AI-110 · Filtros de GET /prestamos (panel de préstamos activos).
describe('PanelPrestamosDto', () => {
  it('acepta la consulta sin parámetros', async () => {
    expect((await validar({})).campos).toEqual([]);
  });

  it('acepta los tres seguimientos de un préstamo activo', async () => {
    for (const estado of ['VIGENTE', 'PROXIMO_A_VENCER', 'VENCIDO']) {
      expect((await validar({ estado })).campos).toEqual([]);
    }
  });

  it('rechaza estados cerrados o desconocidos', async () => {
    for (const estado of ['DEVUELTO', 'ROBO_EXTRAVIO', 'ACTIVO', 'vencido', '']) {
      expect((await validar({ estado })).campos).toEqual(['estado']);
    }
  });

  it('convierte trabajadorId, pagina y porPagina de texto a número', async () => {
    const { dto, campos } = await validar({ trabajadorId: '15', pagina: '2', porPagina: '20' });

    expect(campos).toEqual([]);
    expect(dto.trabajadorId).toBe(15);
    expect(dto.pagina).toBe(2);
    expect(dto.porPagina).toBe(20);
  });

  it('rechaza un trabajadorId no entero o menor que 1', async () => {
    for (const trabajadorId of ['0', '-3', '1.5', 'abc']) {
      expect((await validar({ trabajadorId })).campos).toEqual(['trabajadorId']);
    }
  });

  it('rechaza pagina y porPagina fuera de rango o no numéricos', async () => {
    expect((await validar({ pagina: '0' })).campos).toEqual(['pagina']);
    expect((await validar({ pagina: 'abc' })).campos).toEqual(['pagina']);
    expect((await validar({ porPagina: '0' })).campos).toEqual(['porPagina']);
    expect((await validar({ porPagina: '51' })).campos).toEqual(['porPagina']);
  });

  it('rechaza parámetros que no existen, como limite', async () => {
    expect((await validar({ limite: '5' })).campos).toEqual(['limite']);
  });

  describe('q (búsqueda por código, equipo o solicitante)', () => {
    it('acepta el texto y le quita los espacios de los lados', async () => {
      const { dto, campos } = await validar({ q: '  taladro ' });

      expect(campos).toEqual([]);
      expect(dto.q).toBe('taladro');
    });

    it('trata el texto vacío o solo con espacios como sin búsqueda', async () => {
      for (const q of ['', '   ']) {
        const { dto, campos } = await validar({ q });
        expect(campos).toEqual([]);
        expect(dto.q).toBeUndefined();
      }
    });

    it('rechaza menos de 2 o más de 100 caracteres', async () => {
      expect((await validar({ q: 'a' })).campos).toEqual(['q']);
      expect((await validar({ q: 'a'.repeat(101) })).campos).toEqual(['q']);
    });

    it('rechaza caracteres fuera del patrón de búsqueda', async () => {
      expect((await validar({ q: 'taladro;drop' })).campos).toEqual(['q']);
    });

    it('se combina con estado y custodio', async () => {
      const { campos } = await validar({ q: 'TAL-001', estado: 'VENCIDO', trabajadorId: '15' });
      expect(campos).toEqual([]);
    });
  });
});
