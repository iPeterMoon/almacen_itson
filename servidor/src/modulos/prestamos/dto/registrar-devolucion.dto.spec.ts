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

  // HU9 E1: la fecha y hora de devolución la pone el servidor; no se puede mandar.
  it('rechaza devueltoEn: la fecha de devolución no se captura', async () => {
    expect(await validar({ ...BASE, devueltoEn: '2026-11-25T16:30:00.000Z' })).toEqual([
      'devueltoEn',
    ]);
  });

  it('rechaza campos que el DTO no declara', async () => {
    expect(await validar({ ...BASE, extra: true })).toEqual(['extra']);
  });
});
