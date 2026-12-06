import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:signature/signature.dart';

import '../../../../core/tema/tema.dart';
import '../../../../core/widgets/bloque_firma.dart';
import '../../../../core/widgets/componentes.dart';
import '../entrega_controlador.dart';
import 'campo_autorizo.dart';

/// Paso 4 (Escenario 1): firma de quien entrega y de quien recibe, y constancia
/// opcional de quién autorizó (texto libre). Las firmas se mandan como PNG en
/// base64 junto con la boleta; la app no sube archivos.
class PasoConfirmacion extends ConsumerStatefulWidget {
  const PasoConfirmacion({super.key});

  @override
  ConsumerState<PasoConfirmacion> createState() => _PasoConfirmacionState();
}

class _PasoConfirmacionState extends ConsumerState<PasoConfirmacion> {
  late final SignatureController _entrega;
  late final SignatureController _recibe;

  // [trazos]: la firma que ya se había capturado, para que siga a la vista al
  // regresar a este paso (AI-32).
  SignatureController _crear(
    List<Point> trazos,
    Future<void> Function(SignatureController) alTerminar,
  ) {
    late final SignatureController c;
    c = SignatureController(
      points: List.of(trazos),
      penStrokeWidth: 2.5,
      penColor: Colores.texto,
      exportBackgroundColor: Colors.white,
      onDrawEnd: () => alTerminar(c),
    );
    return c;
  }

  @override
  void initState() {
    super.initState();
    final c = ref.read(entregaControllerProvider.notifier);
    final e = ref.read(entregaControllerProvider);
    _entrega = _crear(
      e.trazosEntrega,
      (ctrl) async => c.setFirmaEntrega(await ctrl.toPngBytes(), ctrl.points),
    );
    _recibe = _crear(
      e.trazosRecibe,
      (ctrl) async => c.setFirmaRecibe(await ctrl.toPngBytes(), ctrl.points),
    );
  }

  @override
  void dispose() {
    _entrega.dispose();
    _recibe.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = ref.watch(entregaControllerProvider);
    final c = ref.read(entregaControllerProvider.notifier);
    final almacenista = ref.watch(almacenistaActualProvider);

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        const TarjetaSeccion(
          titulo: 'Autorización (opcional)',
          subtitulo:
              'Captura el nombre de quien autorizó la entrega, si aplica.',
          child: CampoAutorizo(),
        ),
        const SizedBox(height: 12),
        TarjetaSeccion(
          titulo: 'Firmas y confirmación',
          subtitulo: 'Revisa las firmas antes de registrar la entrega.',
          child: Column(
            children: [
              BloqueFirma(
                etiqueta: 'Entregado por:',
                nombre: almacenista,
                controlador: _entrega,
                alLimpiar: () => c.setFirmaEntrega(null),
              ),
              const SizedBox(height: 12),
              BloqueFirma(
                etiqueta: e.activos.isEmpty
                    ? 'Recibido por:'
                    : 'Recibido por (resguardante):',
                nombre: e.recibidoPor,
                controlador: _recibe,
                alLimpiar: () => c.setFirmaRecibe(null),
                // HU8: al firmar, quien recibe queda a cargo de las herramientas prestadas.
                aviso: e.activos.isEmpty
                    ? null
                    : AvisoCaja(
                        tipo: TipoAviso.info,
                        titulo: 'Resguardo de herramientas',
                        mensaje:
                            'Al firmar, ${e.recibidoPor} queda como resguardante de: '
                            '${e.activos.map((a) => '${a.activo.codigo} ${a.activo.equipo}').join(', ')}. '
                            'Es responsable de devolverlas en la fecha prevista.',
                      ),
              ),
              if (e.error != null) ...[
                const SizedBox(height: 12),
                AvisoCaja(tipo: TipoAviso.error, mensaje: e.error!),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

