import { Module } from '@nestjs/common';
import { AlertasService } from './alertas.service';
import { NotificacionesController } from './notificaciones.controller';

// Módulo 5 Alertas y Notificaciones. Por ahora expone los avisos de préstamos
// vencidos (HU10 E4); más adelante se agregarán push y los avisos de stock crítico.
@Module({
  controllers: [NotificacionesController],
  providers: [AlertasService],
})
export class AlertasModule {}
