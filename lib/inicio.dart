import 'package:material_ui/material_ui.dart';

import 'cotizador/cotizar.dart';
import 'cotizador/folios.dart';
import 'cotizador/generada.dart';
import 'entregas/copia.dart';
import 'entregas/pendientes.dart';
import 'entregas/por_enviar.dart';
import 'estilo.dart';

/// Lo primero que ve el vendedor. Los demás accesos se suman con sus tickets.
class Inicio extends StatefulWidget {
  const Inicio(this.copia, {super.key});

  final Copia copia;

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  int _vueltas = 0;

  /// Al regresar, los últimos folios pueden ser otros.
  Future<void> _abrir(Widget pantalla) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => pantalla),
    );
    if (mounted) setState(() => _vueltas++);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: _lista()),
      // Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
      SafeArea(top: false, child: PorEnviar(widget.copia)),
    ],
  );

  Widget _lista() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
        onPressed: () => _abrir(const Cotizar(generar: generar)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva cotización'),
      ),
      const SizedBox(height: 14),
      TextButton.icon(
        onPressed: () => _abrir(
          Scaffold(
            appBar: AppBar(title: const Text('Entregas pendientes')),
            body: Pendientes(widget.copia),
          ),
        ),
        icon: const Icon(Icons.local_shipping_outlined),
        label: const Text('Entregas pendientes'),
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          const Expanded(child: Titulo('Últimos folios')),
          TextButton(
            style: botonSinFondo,
            onPressed: () => _abrir(const Folios()),
            child: const Text('Ver todos'),
          ),
        ],
      ),
      UltimosFolios(
        key: ValueKey(_vueltas),
        alAbrir: (folio) => _abrir(PantallaFolio(folio)),
      ),
    ],
  );
}
