import 'package:material_ui/material_ui.dart';

import '../cotizador/cotizar.dart';
import '../estilo.dart';
import 'copia.dart';
import 'lista.dart';
import 'registrar.dart';

/// Lo que falta entregar.
class Pendientes extends StatelessWidget {
  const Pendientes(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) => ListaDeFolios(
    copia,
    cuales: (f) => f.pendientes.isNotEmpty,
    detalle: (f) => _Detalle(copia, f),
    vacio: const _TodoEntregado(),
  );
}

class _TodoEntregado extends StatelessWidget {
  const _TodoEntregado();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 44),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(Icons.check_circle_outline, size: 36, color: verde),
          Text('Todo entregado', style: TextStyle(fontWeight: FontWeight.w500)),
        ],
      ),
    ),
  );
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.copia, this.folio);

  final Copia copia;
  final Folio folio;

  Future<void> _entregar(BuildContext context) async {
    // El aviso de la entrega anterior taparía "Siguiente".
    final avisos = ScaffoldMessenger.of(context)..removeCurrentSnackBar();
    final aviso = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => Registrar(copia, folio)),
    );
    if (aviso == null) return;
    avisos
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(aviso), behavior: SnackBarBehavior.floating),
      );
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Tarjeta([
        Text(
          folio.empresa,
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        Dato('Obra', folio.obra ?? 'Sin obra'),
        if (folio.contacto case final contacto?) Dato('Contacto', contacto),
        if (folio.telefono case final telefono?) Dato('Teléfono', telefono),
      ]),
      const SizedBox(height: 14),
      Card(
        child: Column(
          children: [
            ...ListTile.divideTiles(
              color: linea,
              tiles: [
                for (final p in folio.pendientes)
                  ListTile(
                    title: Text(p.descripcion),
                    subtitle: Text(
                      p.loPendiente,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (puedeEntregar) ...[
        const SizedBox(height: 14),
        FilledButton(
          onPressed: () => _entregar(context),
          child: const Text('Registrar entrega'),
        ),
      ],
    ],
  );
}
