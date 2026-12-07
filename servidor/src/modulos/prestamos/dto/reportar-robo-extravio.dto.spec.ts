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

  describe('datos del incidente (AI-103)', () => {
    const BASE = { declaracion: 'Lo sacaron del carro.' };

    it('acepta tipo, fecha, hora y lugar, y quita los espacios del lugar', async () => {
      const { dto, errores } = await validar({
        ...BASE,
        tipo: 'ROBO',
        fechaIncidente: '2026-11-24',
        horaIncidente: '14:30',
        lugar: '  Estacionamiento norte ',
      });

      expect(errores).toEqual([]);
      expect(dto.lugar).toBe('Estacionamiento norte');
    });

    it('son opcionales; un lugar vacío se trata como ausente', async () => {
      expect(await propiedades(BASE)).toEqual([]);
      const { dto, errores } = await validar({ ...BASE, lugar: '   ' });
      expect(errores).toEqual([]);
      expect(dto.lugar).toBeUndefined();
    });

    it('rechaza un tipo distinto de ROBO o EXTRAVIO', async () => {
      for (const tipo of ['OTRO', 'robo', '']) {
        expect(await propiedades({ ...BASE, tipo })).toEqual(['tipo']);
      }
    });

    it('rechaza una fecha que no es AAAA-MM-DD o no existe', async () => {
      for (const fechaIncidente of ['24/11/2026', '2026-11-24T10:00:00Z', '2026-02-30', 20261124]) {
        expect(await propiedades({ ...BASE, fechaIncidente })).toEqual(['fechaIncidente']);
      }
    });

    it('rechaza una hora que no es HH:MM de 24 horas', async () => {
      for (const horaIncidente of ['2:30', '24:00', '14:60', '14:30:00', '2:30 pm']) {
        expect(await propiedades({ ...BASE, horaIncidente })).toEqual(['horaIncidente']);
      }
    });

    it('rechaza la hora sin la fecha del incidente (400, no 422 de la base)', async () => {
      const { errores } = await validar({ ...BASE, horaIncidente: '10:00' });
      expect(errores.map((e) => e.property)).toEqual(['horaIncidente']);
      expect(Object.values(errores[0].constraints ?? {})).toEqual([
        'Indica la fecha del incidente junto con la hora.',
      ]);
      expect(
        await propiedades({ ...BASE, fechaIncidente: '2026-11-24', horaIncidente: '10:00' }),
      ).toEqual([]);
    });

    it('rechaza un lugar de más de 100 caracteres', async () => {
      expect(await propiedades({ ...BASE, lugar: 'a'.repeat(100) })).toEqual([]);
      expect(await propiedades({ ...BASE, lugar: 'a'.repeat(101) })).toEqual(['lugar']);
    });
  });

  it('rechaza campos que el DTO no declara', async () => {
    expect(await propiedades({ declaracion: 'Se perdió', folio: 'ROB-1' })).toEqual(['folio']);
  });
});
