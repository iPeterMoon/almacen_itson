import { Injectable } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { SupabaseService } from '../../supabase/supabase.service';
import { ErrorNegocio } from '../errores/error-negocio';
import type { TipoFirma } from './tipos-firma';

// Reglas del bucket privado "firmas": tamaño máximo y firmas de archivo permitidas.
// La extensión se decide por el contenido real, no por el nombre que manda el cliente.
const TAMANO_MAXIMO_FIRMA = 512 * 1024;
const EXTENSIONES = {
  png: { tipoMime: 'image/png', firma: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a] },
  jpg: { tipoMime: 'image/jpeg', firma: [0xff, 0xd8, 0xff] },
} as const;
const NOMBRE_DE_FIRMA: Record<TipoFirma, string> = {
  RECIBE: 'firma-recibe',
  ENTREGA: 'firma-entrega',
};

// Sube firmas al bucket privado con el token del usuario. La ruta incluye el campus
// porque la política de Storage exige que la primera carpeta esté entre los campus
// del usuario. Lo comparten la entrega de boletas y la devolución de préstamos.
@Injectable()
export class FirmasService {
  constructor(private readonly supabase: SupabaseService) {}

  async subir(
    token: string,
    imagenBase64: string,
    campusId: number,
    tipo: TipoFirma,
  ): Promise<{ ruta: string }> {
    if (!Number.isInteger(campusId) || campusId <= 0) {
      throw new ErrorNegocio('CAMPUS_INVALIDO', 'No se pudo determinar el campus de la firma.');
    }

    const { datos, extension, tipoMime } = this.decodificar(imagenBase64);
    const ruta = `${campusId}/${randomUUID()}-${NOMBRE_DE_FIRMA[tipo]}.${extension}`;

    const { error } = await this.supabase
      .clienteDeUsuario(token)
      .storage.from('firmas')
      .upload(ruta, datos, { contentType: tipoMime, upsert: false });

    if (error) throw new ErrorNegocio('FIRMA_NO_SUBIDA', error.message);
    return { ruta };
  }

  // Permite validar todas las firmas de una petición antes de subir la primera, para
  // no dejar archivos huérfanos si una de ellas viene corrupta.
  validar(imagenBase64: string): void {
    this.decodificar(imagenBase64);
  }

  // Acepta base64 puro o data URL. Se valida el contenido real (magic bytes) para no
  // confiar en el MIME que declare el cliente.
  private decodificar(imagenBase64: string): {
    datos: Buffer;
    extension: string;
    tipoMime: string;
  } {
    const valor = imagenBase64.trim();
    const conPrefijo = /^data:image\/[a-zA-Z0-9.+-]+;base64,(.*)$/s.exec(valor);
    const base64 = (conPrefijo ? conPrefijo[1] : valor).replace(/\s/g, '');

    if (!base64 || !/^[A-Za-z0-9+/]+={0,2}$/.test(base64)) {
      throw new ErrorNegocio('FIRMA_INVALIDA', 'La firma no es una imagen en base64 válida.');
    }

    const datos = Buffer.from(base64, 'base64');
    if (datos.length === 0) {
      throw new ErrorNegocio('FIRMA_INVALIDA', 'La firma está vacía.');
    }
    if (datos.length > TAMANO_MAXIMO_FIRMA) {
      throw new ErrorNegocio('FIRMA_INVALIDA', 'La firma supera el máximo de 500 KB.');
    }

    if (this.tieneFirma(datos, EXTENSIONES.png.firma)) {
      return { datos, extension: 'png', tipoMime: EXTENSIONES.png.tipoMime };
    }
    if (this.tieneFirma(datos, EXTENSIONES.jpg.firma)) {
      return { datos, extension: 'jpg', tipoMime: EXTENSIONES.jpg.tipoMime };
    }
    const esWebp =
      datos.subarray(0, 4).toString('ascii') === 'RIFF' &&
      datos.subarray(8, 12).toString('ascii') === 'WEBP';
    if (esWebp) {
      return { datos, extension: 'webp', tipoMime: 'image/webp' };
    }

    throw new ErrorNegocio('FIRMA_INVALIDA', 'La firma debe ser una imagen PNG, JPG o WebP.');
  }

  // Compara el inicio del archivo con las firmas PNG/JPEG.
  private tieneFirma(datos: Buffer, firma: readonly number[]): boolean {
    return firma.every((byte, indice) => datos[indice] === byte);
  }
}
