import 'package:material_ui/material_ui.dart';

import 'cotizador/cotizar.dart';
import 'cotizador/folios.dart';
import 'entregas/copia.dart';
import 'entregas/por_enviar.dart';
import 'estilo.dart';
import 'menu.dart';

/// Lo primero que ve el vendedor.
class Inicio extends StatelessWidget {
  const Inicio(this.copia, this.recorrido, {super.key});

  final Copia copia;
  final Recorrido recorrido;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: _lista(context)),
      // Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
      SafeArea(top: false, child: PorEnviar(copia)),
    ],
  );

  Widget _lista(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (!ConMenu.de(context)) ...[
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
          onPressed: () => _abrir(context, cotizacionNueva),
          icon: Icon(cotizacionNueva.icono),
          label: Text(cotizacionNueva.titulo),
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
          children: [for (final m in modulosDeEntregas) _acceso(context, m)],
        ),
        const SizedBox(height: 14),
      ],
      Row(
        children: [
          const Expanded(child: Titulo('Últimos folios')),
          TextButton(
            style: botonSinFondo,
            onPressed: () => _abrir(context, folios),
            child: const Text('Ver todos'),
          ),
        ],
      ),
      // Al regresar pueden ser otros.
      ListenableBuilder(
        listenable: recorrido,
        builder: (context, _) => UltimosFolios(
          key: ValueKey(recorrido.vueltas),
          alAbrir: (folio) => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => PantallaFolio(folio)),
          ),
        ),
      ),
    ],
  );

  void _abrir(BuildContext context, Modulo modulo) =>
      Navigator.push(context, rutaDe(modulo, copia));

  Widget _acceso(BuildContext context, Modulo modulo) => TextButton.icon(
    style: TextButton.styleFrom(
      alignment: Alignment.centerLeft,
      backgroundColor: Colors.white,
      side: const BorderSide(color: linea),
    ),
    onPressed: () => _abrir(context, modulo),
    icon: Icon(modulo.icono),
    label: Text(
      modulo.titulo,
      style: const TextStyle(color: texto, fontWeight: FontWeight.w400),
    ),
  );
}
