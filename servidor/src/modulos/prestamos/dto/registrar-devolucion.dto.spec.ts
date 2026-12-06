import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { RegistrarDevolucionDto } from './registrar-devolucion.dto';

const FIRMA = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB';

async function validar(cuerpo: Record<string, unknown>) {
  const dto = plainToInstance(RegistrarDevolucionDto, cuerpo);
  const errores = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  return errores.map((e) => e.property).sort();
}

const BASE = {
  condicion: 'BUEN_ESTADO',
  firmaEntrega: FIRMA,
  firmaRecibe: FIRMA,
};

describe('RegistrarDevolucionDto', () => {
  it('acepta buen estado sin descripción del daño', async () => {
    expect(await validar(BASE)).toEqual([]);
  });

  it('acepta dañado con descripción y observaciones', async () => {
    expect(
      await validar({
        ...BASE,
        condicion: 'DANADO',
        descripcionDano: 'Broca trabada',
        observaciones: 'Se entregó con estuche',
      }),
    ).toEqual([]);
  });

  it('exige la descripción cuando el activo regresa dañado', async () => {
    expect(await validar({ ...BASE, condicion: 'DANADO' })).toEqual(['descripcionDano']);
    expect(await validar({ ...BASE, condicion: 'DANADO', descripcionDano: '' })).toEqual([
      'descripcionDano',
    ]);
    expect(await validar({ ...BASE, condicion: 'DANADO', descripcionDano: '   ' })).toEqual([
      'descripcionDano',
    ]);
  });

  it('acepta buen estado con la descripción vacía o ausente', async () => {
    expect(await validar(BASE)).toEqual([]);
    expect(await validar({ ...BASE, descripcionDano: '' })).toEqual([]);
    expect(await validar({ ...BASE, descripcionDano: '   ' })).toEqual([]);
  });

  it('valida el texto cuando se manda con contenido', async () => {
    expect(await validar({ ...BASE, descripcionDano: 12 })).toEqual(['descripcionDano']);
  });

  it('rechaza una condición distinta de BUEN_ESTADO o DANADO', async () => {
    expect(await validar({ ...BASE, condicion: 'REGULAR' })).toEqual(['condicion']);
    expect(await validar({ ...BASE, condicion: undefined })).toEqual(['condicion']);
  });

  it('exige las dos firmas', async () => {
    expect(await validar({ condicion: 'BUEN_ESTADO' })).toEqual(['firmaEntrega', 'firmaRecibe']);
    expect(await validar({ ...BASE, firmaEntrega: '', firmaRecibe: '   ' })).toEqual([
      'firmaEntrega',
    ]);
  });

  it('rechaza textos de más de 255 caracteres', async () => {
    const largo = 'a'.repeat(256);
    expect(await validar({ ...BASE, observaciones: largo })).toEqual(['observaciones']);
    expect(await validar({ ...BASE, condicion: 'DANADO', descripcionDano: largo })).toEqual([
      'descripcionDano',
    ]);
  });

  it('acepta la fecha de devolución en ISO 8601 o sin ella', async () => {
    expect(await validar({ ...BASE, devueltoEn: '2026-11-25T16:30:00.000Z' })).toEqual([]);
    expect(await validar({ ...BASE, devueltoEn: '2026-11-25T09:30:00-07:00' })).toEqual([]);
    expect(await validar(BASE)).toEqual([]);
  });

  it('rechaza una fecha de devolución que no es ISO 8601', async () => {
    for (const devueltoEn of ['25/11/2026', 'mañana', '2026-13-01T00:00:00Z', 123]) {
      expect(await validar({ ...BASE, devueltoEn })).toEqual(['devueltoEn']);
    }
  });

  it('rechaza campos que el DTO no declara', async () => {
    expect(await validar({ ...BASE, extra: true })).toEqual(['extra']);
  });
});
