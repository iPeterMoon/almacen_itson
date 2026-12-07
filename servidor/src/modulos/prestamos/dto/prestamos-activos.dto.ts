import { HistorialPrestamosDto } from './historial-prestamos.dto';

// Búsqueda de préstamos activos (HU9): mismos parámetros y validación que el
// historial (q, pagina, porPagina). Se hereda para no duplicar las reglas del texto;
// la diferencia está en el servicio, que solo pide préstamos ACTIVO.
export class PrestamosActivosDto extends HistorialPrestamosDto {}
