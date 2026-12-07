/// Nombre del archivo en "Content-Disposition: attachment; filename=..." de una
/// descarga del servidor (los Excel del historial de boletas y de préstamos). Si
/// no viene, se usa [porDefecto].
String nombreEnContentDisposition(
  String? contentDisposition, {
  required String porDefecto,
}) {
  final nombre = RegExp(r'filename="?([^";]+)"?')
      .firstMatch(contentDisposition ?? '')
      ?.group(1);
  return (nombre == null || nombre.trim().isEmpty) ? porDefecto : nombre.trim();
}
