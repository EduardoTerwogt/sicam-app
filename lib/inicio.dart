import 'package:material_ui/material_ui.dart';

import 'cotizador/cotizar.dart';
import 'cotizador/folios.dart';
import 'entregas/copia.dart';
import 'entregas/por_enviar.dart';
import 'estilo.dart';
import 'menu.dart';
import 'tabla.dart';

/// Lo primero que ve el vendedor.
class Inicio extends StatelessWidget {
  const Inicio(this.copia, this.recorrido, {super.key});

  final Copia copia;
  final Recorrido recorrido;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: ConMenu.de(context) ? _tabla(context) : _lista(context)),
      // Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
      SafeArea(top: false, child: PorEnviar(copia)),
    ],
  );

  Widget _tabla(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Align(
      alignment: Alignment.topCenter,
      child: TarjetaConCabecera(
        titulo: 'Últimos folios',
        cabecera: _verTodos(context),
        child: _ultimos(
          enTabla: true,
          alAbrir: (folio) => Navigator.push(
            context,
            rutaDe(folios, copia, pantalla: Folios(copia, abierto: folio)),
          ),
        ),
      ),
    ),
  );

  Widget _lista(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      nuevaCotizacion(context, copia),
      const SizedBox(height: 12),
      GridView(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisExtent: MediaQuery.textScalerOf(context).scale(64),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
        ),
        children: [for (final m in modulosDeEntregas) _acceso(context, m)],
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          const Expanded(child: Titulo('Últimos folios')),
          _verTodos(context),
        ],
      ),
      _ultimos(
        alAbrir: (folio) => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => PantallaFolio(folio)),
        ),
      ),
    ],
  );

  Widget _verTodos(BuildContext context) => TextButton(
    style: botonSinFondo,
    onPressed: () => Navigator.push(context, rutaDe(folios, copia)),
    child: const Text('Ver todos'),
  );

  /// Al regresar pueden ser otros.
  Widget _ultimos({
    bool enTabla = false,
    required ValueChanged<String> alAbrir,
  }) => ListenableBuilder(
    listenable: recorrido,
    builder: (context, _) => UltimosFolios(
      key: ValueKey(recorrido.vueltas),
      enTabla: enTabla,
      alAbrir: alAbrir,
    ),
  );

  Widget _acceso(BuildContext context, Modulo modulo) => Card(
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => Navigator.push(context, rutaDe(modulo, copia)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          spacing: 10,
          children: [
            IconoDeModulo(modulo.icono, modulo.color, lado: 32),
            Expanded(
              child: Text(
                modulo.titulo,
                style: Theme.of(context).textTheme.bodySmall
                    ?.merge(negrita)
                    .copyWith(color: texto),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
