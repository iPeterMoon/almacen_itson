import ExcelJS from 'exceljs';
import { fechaHoraHermosillo, generarXlsx } from './libro-excel';

async function leer(archivo: Buffer) {
  const libro = new ExcelJS.Workbook();
  await libro.xlsx.load(archivo as unknown as ArrayBuffer);
  return libro.worksheets[0];
}

describe('generarXlsx', () => {
  it('escribe la cabecera y las filas en el orden recibido', async () => {
    const hoja = await leer(
      await generarXlsx({
        nombre: 'Préstamos',
        cabeceras: ['código', 'días'],
        anchos: [20, 10],
        filas: [
          ['ACT-1', 2],
          ['ACT-2', ''],
        ],
      }),
    );

    expect(hoja.name).toBe('Préstamos');
    expect(hoja.getRow(1).values).toEqual([undefined, 'código', 'días']);
    expect(hoja.getRow(2).values).toEqual([undefined, 'ACT-1', 2]);
    expect(hoja.getCell('A3').value).toBe('ACT-2');
    expect(hoja.rowCount).toBe(3);
  });

  it('da formato a la cabecera, los anchos y la deja fija', async () => {
    const hoja = await leer(
      await generarXlsx({ nombre: 'Hoja', cabeceras: ['a', 'b'], anchos: [22, 18], filas: [] }),
    );

    expect(hoja.getRow(1).font?.bold).toBe(true);
    expect(hoja.getCell('A1').fill).toMatchObject({ fgColor: { argb: 'FFE8EEF7' } });
    expect(hoja.getColumn(1).width).toBe(22);
    expect(hoja.getColumn(2).width).toBe(18);
    expect(hoja.views[0]).toMatchObject({ state: 'frozen', ySplit: 1 });
  });

  it('sin filas deja solo la cabecera', async () => {
    const hoja = await leer(
      await generarXlsx({ nombre: 'Hoja', cabeceras: ['a'], anchos: [10], filas: [] }),
    );
    expect(hoja.rowCount).toBe(1);
  });
});

describe('fechaHoraHermosillo', () => {
  it('convierte a la hora de Hermosillo (UTC-7)', () => {
    expect(fechaHoraHermosillo('2026-12-03T02:30:00.000Z')).toBe('2026-12-02 19:30');
  });

  it('devuelve vacío sin fecha o con una fecha inválida', () => {
    expect(fechaHoraHermosillo(null)).toBe('');
    expect(fechaHoraHermosillo(undefined)).toBe('');
    expect(fechaHoraHermosillo('no es fecha')).toBe('');
  });
});
