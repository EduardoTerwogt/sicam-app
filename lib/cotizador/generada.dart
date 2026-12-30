import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
import 'calculos.dart';
import 'cotizacion.dart';
import 'cotizar.dart';
import 'guardar.dart';

/// Guarda la cotización y regresa la pantalla con su folio.
Future<Widget> generar(Cotizacion cotizacion) async {
  try {
    return Generada(
      folio: await guardar(cotizacion.clave, cotizacion.aJson()),
      empresa: cotizacion.empresa,
      total: cotizacion.totales.total,
    );
  } on NoGuardado catch (error) {
    if (error.yaExiste) cotizacion.clave = Cotizacion().clave;
    rethrow;
  }
}

/// El folio recién creado. El PDF y compartir llegan con el #12.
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          const Icon(Icons.check_circle_outline, size: 72, color: verde),
          Text('$folio lista', style: Theme.of(context).textTheme.titleLarge),
          Text(empresa, textAlign: TextAlign.center),
          Text(pesos(total)),
        ],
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
