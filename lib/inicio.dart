import 'package:material_ui/material_ui.dart';

import 'cotizador/cotizar.dart';
import 'cotizador/folios.dart';
import 'cotizador/generada.dart';
import 'entregas/copia.dart';
import 'entregas/por_enviar.dart';
import 'entregas/secciones.dart';
import 'estilo.dart';

/// Lo primero que ve el vendedor.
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
      GridView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: MediaQuery.textScalerOf(context).scale(60),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
        ),
        children: [for (final s in secciones) _acceso(s)],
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

  Widget _acceso(Seccion seccion) => TextButton.icon(
    style: TextButton.styleFrom(
      alignment: Alignment.centerLeft,
      backgroundColor: Colors.white,
      side: const BorderSide(color: linea),
    ),
    onPressed: () => _abrir(
      Scaffold(
        appBar: AppBar(title: Text(seccion.titulo)),
        body: seccion.abrir(widget.copia),
      ),
    ),
    icon: Icon(seccion.icono),
    label: Text(
      seccion.titulo,
      style: const TextStyle(color: texto, fontWeight: FontWeight.w400),
    ),
  );
}
