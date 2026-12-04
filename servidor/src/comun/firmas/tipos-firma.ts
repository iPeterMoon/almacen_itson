// Tipos de firma que comparten la entrega de boletas y la devolución de préstamos.
export const TIPOS_FIRMA = ['RECIBE', 'ENTREGA'] as const;

export type TipoFirma = (typeof TIPOS_FIRMA)[number];
