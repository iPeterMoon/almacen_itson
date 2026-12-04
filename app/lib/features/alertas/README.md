Alertas y notificaciones del usuario.

- `datos/`: `NotificacionesRepositorio` (GET /notificaciones, PATCH /notificaciones/leidas).
- `presentacion/`: `CampanaAvisos` (contador en el encabezado) y la lista de avisos (HU10 E4).
  `proveedorAbrirDetallePrestamo` por defecto abre el modal `PrestamoDetalleModal` (HU10) con `GET /prestamos/:id`; sigue siendo sobreescribible (null = solo marcar como leído).
