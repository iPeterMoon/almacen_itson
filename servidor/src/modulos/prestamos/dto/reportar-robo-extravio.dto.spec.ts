import { plainToInstance } from 'class-transformer';
import { validate } from 'class-validator';
import { ReportarRoboExtravioDto } from './reportar-robo-extravio.dto';

// Simula el ValidationPipe global: transforma y valida con la lista blanca.
async function validar(cuerpo: Record<string, unknown>) {
  const dto = plainToInstance(ReportarRoboExtravioDto, cuerpo);
  const errores = await validate(dto, { whitelist: true, forbidNonWhitelisted: true });
  return { dto, errores };
}

async function propiedades(cuerpo: Record<string, unknown>) {
  const { errores } = await validar(cuerpo);
  return errores.map((e) => e.property).sort();
}

describe('ReportarRoboExtravioDto', () => {
  it('acepta una declaración corta, sin mínimo de caracteres', async () => {
    expect(await propiedades({ declaracion: 'Se perdió' })).toEqual([]);
    expect(await propiedades({ declaracion: 'x' })).toEqual([]);
  });

  it('quita los espacios de las orillas', async () => {
    const { dto, errores } = await validar({ declaracion: '  Me lo robaron en el camión.  ' });
    expect(errores).toEqual([]);
    expect(dto.declaracion).toBe('Me lo robaron en el camión.');
  });

  it('exige la declaración', async () => {
    expect(await propiedades({})).toEqual(['declaracion']);
    expect(await propiedades({ declaracion: null })).toEqual(['declaracion']);
    expect(await propiedades({ declaracion: '' })).toEqual(['declaracion']);
    expect(await propiedades({ declaracion: '   \n\t ' })).toEqual(['declaracion']);
  });

  it('responde un solo mensaje cuando falta, está vacía o no es texto', async () => {
    for (const cuerpo of [{}, { declaracion: '   ' }, { declaracion: null }, { declaracion: 5 }]) {
      const { errores } = await validar(cuerpo);
      expect(Object.values(errores[0].constraints ?? {})).toEqual([
        'Captura la declaración del trabajador.',
      ]);
    }
  });

  it('responde un solo mensaje cuando pasa del límite', async () => {
    const { errores } = await validar({ declaracion: 'a'.repeat(256) });
    expect(Object.values(errores[0].constraints ?? {})).toEqual([
      'La declaración no puede pasar de 255 caracteres.',
    ]);
  });

  it('rechaza una declaración que no es texto', async () => {
    expect(await propiedades({ declaracion: 123 })).toEqual(['declaracion']);
    expect(await propiedades({ declaracion: ['Se perdió'] })).toEqual(['declaracion']);
  });

  // Mismo borde que el CHECK de la base (255).
  it('acepta hasta 255 caracteres y rechaza más', async () => {
    expect(await propiedades({ declaracion: 'a'.repeat(255) })).toEqual([]);
    expect(await propiedades({ declaracion: 'a'.repeat(256) })).toEqual(['declaracion']);
  });

  it('mide el límite sin contar los espacios de las orillas', async () => {
    expect(await propiedades({ declaracion: `  ${'a'.repeat(255)}  ` })).toEqual([]);
  });

  it('rechaza campos que el DTO no declara', async () => {
    expect(await propiedades({ declaracion: 'Se perdió', folio: 'ROB-1' })).toEqual(['folio']);
  });
});
