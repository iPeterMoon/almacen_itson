import { CACHE_MANAGER } from '@nestjs/cache-manager';
import { Module } from '@nestjs/common';
import { crearCacheEnMemoria } from '../../comun/cache/cache-busqueda-campus';
import { ActivosController } from './activos.controller';
import { ActivosService } from './activos.service';
import { CacheActivosService } from './cache-activos.service';
import { DevolucionesService } from './devoluciones.service';
import { PrestamosController } from './prestamos.controller';
import { PrestamosService } from './prestamos.service';
import { RoboExtravioService } from './robo-extravio.service';

// Módulo 3 Préstamos y Herramientas: la búsqueda de activos para la boleta (HU8), la
// devolución y el reporte de robo o extravío (HU9) y el panel de préstamos (HU10). El
// préstamo en sí lo registra crear_boleta en ventanilla, que usa CacheActivosService
// para descartar la búsqueda guardada al prestar; la devolución y el robo/extravío la
// descartan al cerrar el préstamo.
@Module({
  controllers: [ActivosController, PrestamosController],
  providers: [
    ActivosService,
    PrestamosService,
    DevolucionesService,
    RoboExtravioService,
    CacheActivosService,
    // Caché en memoria del proceso (AI-49); Redis solo si el tráfico lo exige.
    { provide: CACHE_MANAGER, useFactory: crearCacheEnMemoria },
  ],
  exports: [CacheActivosService],
})
export class PrestamosModule {}
