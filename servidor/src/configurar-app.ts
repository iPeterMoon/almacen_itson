import { INestApplication, ValidationPipe } from '@nestjs/common';
import type { NestExpressApplication } from '@nestjs/platform-express';
import { DocumentBuilder, SwaggerModule } from '@nestjs/swagger';
import { registrarLogsPeticiones } from './comun/middlewares/log-peticiones.middleware';

export const PREFIJO_API = 'api/v1';

// La devolución manda dos firmas en base64 dentro del JSON. Con el límite por
// defecto de Express (100 KB) una firma de 200 KB no cabría; 2 MB deja margen
// para dos imágenes de hasta 500 KB más el resto del cuerpo.
export const LIMITE_CUERPO_JSON = '2mb';

// Compartido con las pruebas e2e para probar la app tal como corre en producción.
export function configurarApp(app: INestApplication, opciones: { swagger?: boolean } = {}): void {
  // Se registra antes del parser que Nest agrega al inicializar; el primero que
  // atiende la petición es este.
  (app as NestExpressApplication).useBodyParser('json', { limit: LIMITE_CUERPO_JSON });
  app.setGlobalPrefix(PREFIJO_API);
  // Antes de los guards y de los pipes: así incluso una petición rechazada por
  // validación, autenticación o un error inesperado deja su log.
  app.use(registrarLogsPeticiones);
  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      forbidNonWhitelisted: true,
      transform: true,
    }),
  );

  if (opciones.swagger ?? true) {
    const documento = SwaggerModule.createDocument(
      app,
      new DocumentBuilder()
        .setTitle('Almacenes ITSON API')
        .setDescription(
          'API REST que consume la app Flutter. Errores: { codigo, mensaje }. ' +
            'Autenticación: Authorization: Bearer <token de Supabase Auth>.',
        )
        .setVersion('0.1.0')
        .addBearerAuth()
        .build(),
    );
    SwaggerModule.setup('docs', app, documento);
  }
}
