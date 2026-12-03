import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { HistorialPrestamosDto } from './historial-prestamos.dto';

// Simula el ValidationPipe global: transforma el query string y lo valida,
// rechazando parámetros que el DTO no declara.
async function validar(consulta: Record<string, unknown>) {
  const dto = plainToInstance(HistorialPrestamosDto, consulta);
  const errores = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  return { dto, campos: errores.map((e) => e.property).sort() };
}

// HU10 · Búsqueda de GET /prestamos/historial.
describe('HistorialPrestamosDto', () => {
  it('acepta la consulta sin parámetros', async () => {
    expect((await validar({})).campos).toEqual([]);
  });

  it('acepta un texto y una paginación válidos', async () => {
    const { dto, campos } = await validar({ q: 'taladro', pagina: '2', porPagina: '20' });

    expect(campos).toEqual([]);
    expect(dto.q).toBe('taladro');
    expect(dto.pagina).toBe(2);
    expect(dto.porPagina).toBe(20);
  });

  it('recorta los espacios del texto y deja vacío como ausente', async () => {
    expect((await validar({ q: '  taladro  ' })).dto.q).toBe('taladro');
    expect((await validar({ q: '   ' })).dto.q).toBeUndefined();
  });

  it('rechaza un texto de un carácter', async () => {
    expect((await validar({ q: 'a' })).campos).toEqual(['q']);
    expect((await validar({ q: '  a  ' })).campos).toEqual(['q']);
  });

  it('rechaza caracteres especiales y comodines', async () => {
    for (const q of ['taladro,', 'taladro(', 'taladro%', 'taladro_', 'taladro*']) {
      expect((await validar({ q })).campos).toEqual(['q']);
    }
  });

  it('acepta acentos y los signos permitidos', async () => {
    for (const q of ['Pérez', 'TAL-001', '3/8', 'llave #4', "juan's"]) {
      expect((await validar({ q })).campos).toEqual([]);
    }
  });

  it('rechaza un texto de más de 100 caracteres', async () => {
    expect((await validar({ q: 'a'.repeat(101) })).campos).toEqual(['q']);
  });

  it('rechaza pagina y porPagina fuera de rango o no numéricos', async () => {
    expect((await validar({ pagina: '0' })).campos).toEqual(['pagina']);
    expect((await validar({ pagina: 'abc' })).campos).toEqual(['pagina']);
    expect((await validar({ porPagina: '0' })).campos).toEqual(['porPagina']);
    expect((await validar({ porPagina: '51' })).campos).toEqual(['porPagina']);
  });

  it('rechaza parámetros que no existen, como estado, trabajadorId o limite', async () => {
    expect((await validar({ estado: 'VENCIDO' })).campos).toEqual(['estado']);
    expect((await validar({ trabajadorId: '15' })).campos).toEqual(['trabajadorId']);
    expect((await validar({ limite: '5' })).campos).toEqual(['limite']);
  });
});
