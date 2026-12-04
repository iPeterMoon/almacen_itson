import { Global, Module } from '@nestjs/common';
import { FirmasService } from './firmas.service';

// El bucket de firmas lo usan módulos distintos (ventanilla y préstamos), así que
// el servicio queda disponible globalmente como SupabaseService.
@Global()
@Module({
  providers: [FirmasService],
  exports: [FirmasService],
})
export class FirmasModule {}
