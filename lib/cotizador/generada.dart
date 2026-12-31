import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../estilo.dart';
import '../pdf.dart';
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
    return Generada(folio: folio, empresa: empresa, total: total);
  } on NoGuardado catch (error) {
    if (error.yaExiste) cotizacion.clave = Cotizacion().clave;
    rethrow;
  }
}

/// El PDF de la versión vigente. El servidor lo crea la primera vez y lo guarda.
Future<Uint8List> pdfDeCotizacion(String folio) async {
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
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cotización')),
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            spacing: 8,
            children: [
              const Icon(Icons.check_circle_outline, size: 72, color: verde),
              Text(
                '$folio lista',
                style: Theme.of(context).textTheme.titleLarge,
              ),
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
              const SizedBox(height: 8),
              ArchivoPdf(
                nombre: '$folio Cotización.pdf',
                detalle: 'Versión 1',
                pedir: () => pdfDeCotizacion(folio),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.all(16),
      child: Center(
        heightFactor: 1,
        child: TextButton(
          onPressed: () => Navigator.pushReplacement(
            context,
            MaterialPageRoute<void>(
              builder: (_) => const Cotizar(generar: generar),
            ),
          ),
          child: const Text('Otra cotización'),
        ),
      ),
    ),
  );
}
