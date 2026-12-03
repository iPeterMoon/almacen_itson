import ExcelJS from 'exceljs';

// Generador de Excel compartido por las exportaciones: historial de boletas (HU11)
// y préstamos (HU10, AI-112). Todas usan el mismo formato: una hoja, cabecera en
// negritas con fondo claro y fija al desplazarse, y fechas en hora de Hermosillo.

export const TIPO_CONTENIDO_XLSX =
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

export type CeldaExcel = string | number;

export interface HojaExcel {
  nombre: string;
  cabeceras: readonly string[];
  // Ancho de cada columna, en el mismo orden que las cabeceras.
  anchos: readonly number[];
  filas: Iterable<readonly CeldaExcel[]>;
}

export async function generarXlsx(hoja: HojaExcel): Promise<Buffer> {
  const libro = new ExcelJS.Workbook();
  libro.creator = 'Almacenes ITSON';
  const pestana = libro.addWorksheet(hoja.nombre);
  pestana.addRow([...hoja.cabeceras]);
  for (const fila of hoja.filas) pestana.addRow([...fila]);

  const cabecera = pestana.getRow(1);
  cabecera.font = { bold: true };
  cabecera.eachCell((celda) => {
    celda.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFE8EEF7' } };
  });
  pestana.columns = hoja.anchos.map((width) => ({ width }));
  pestana.views = [{ state: 'frozen', ySplit: 1 }];

  return Buffer.from(await libro.xlsx.writeBuffer());
}

// "AAAA-MM-DD HH:MM" en hora de Hermosillo; vacío si no hay fecha o no es válida.
export function fechaHoraHermosillo(fechaIso: string | null | undefined): string {
  if (!fechaIso) return '';
  const fecha = new Date(fechaIso);
  if (Number.isNaN(fecha.getTime())) return '';
  return new Intl.DateTimeFormat('sv-SE', {
    timeZone: 'America/Hermosillo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  }).format(fecha);
}
