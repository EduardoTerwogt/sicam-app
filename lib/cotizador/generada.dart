import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../estilo.dart';
import '../pdf.dart';
import '../recientes.dart';
import 'calculos.dart';
import 'cotizacion.dart';
import 'cotizar.dart';
import 'guardar.dart';

/// Guarda la cotización y regresa la pantalla con su folio.
Future<Widget> generar(Cotizacion cotizacion) async {
  // Se toma antes de enviar: la pantalla muestra justo lo que se guardó.
  final (datos, empresa, total) = (
    cotizacion.aJson(),
    cotizacion.empresa,
    cotizacion.totales.total,
  );
  try {
    final folio = await guardar(cotizacion.clave, datos);
    busquedasRecientes
        .vaciar(); // Quizá cambió un precio o hay clientes nuevos.
    return Generada(folio: folio, empresa: empresa, total: total);
  } on NoGuardado catch (error) {
    if (error.yaExiste) cotizacion.clave = nuevaClave();
    rethrow;
  }
}

/// El PDF de la [version] vigente. El servidor lo crea la primera vez y lo guarda.
Future<Uint8List> pdfDeCotizacion(String folio, int version) async {
  final clave = (folio, version);
  return archivosRecientes.leer<Uint8List>(clave) ??
      await archivosRecientes.traer(clave, () => _pedirPdf(folio));
}

Future<Uint8List> _pedirPdf(String folio) async {
  final respuesta = await Supabase.instance.client.functions
      .invoke(
        'cotizacion-pdf',
        body: {'folio': folio},
        region: 'us-east-1', // Junto a la base; sin esto corre en otra región.
      )
      .timeout(const Duration(seconds: 20));
  return respuesta.data as Uint8List;
}

/// El folio recién creado, con su PDF listo para compartir.
class Generada extends StatelessWidget {
  const Generada({
    super.key,
    required this.folio,
    required this.empresa,
    required this.total,
  });

  final String folio;
  final String empresa;
  final double total;

  @override
  Widget build(BuildContext context) => ListoParaEnviar(
    barra: 'Cotización',
    titulo: '$folio lista',
    datos: [
      Text(
        empresa,
        textAlign: TextAlign.center,
        style: const TextStyle(color: textoSuave),
      ),
      Text(
        pesos(total),
        style: const TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w500,
          color: verde,
        ),
      ),
    ],
    archivo: ArchivoPdf(
      nombre: '$folio Cotización.pdf',
      detalle: 'Versión 1',
      pedir: () => pdfDeCotizacion(folio, 1),
    ),
    seguir: 'Otra cotización',
    alSeguir: () => Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => const Cotizar(generar: generar)),
    ),
  );
}
