import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../datos/prestamo_detalle.dart';
import '../datos/prestamos_repositorio.dart';

/// Detalle de un préstamo por id (GET /prestamos/:id), para el modal HU10.
/// `autoDispose`: al cerrar el modal se cancela si nadie escucha; `family` por id.
final proveedorPrestamoDetalle = FutureProvider.autoDispose
    .family<PrestamoDetalle, int>((ref, id) {
      return ref.watch(proveedorPrestamosRepositorio).obtener(id);
    });
