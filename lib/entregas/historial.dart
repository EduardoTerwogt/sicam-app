import 'package:material_ui/material_ui.dart';

import '../cotizador/cotizar.dart';
import '../cotizador/folios.dart' show Avance;
import '../estilo.dart';
import '../etiqueta.dart';
import '../pdf.dart';
import 'copia.dart';
import 'entrega.dart';
import 'lista.dart';

/// Lo entregado y lo pendiente de cada folio, con sus comprobantes para compartirlos otra vez.
class Historial extends StatelessWidget {
  const Historial(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) => ListaDeFolios(
    copia,
    cuales: (f) => f.entregas.isNotEmpty,
    detalle: (f) => _Detalle(copia, f),
    vacio: const Padding(
      padding: EdgeInsets.symmetric(vertical: 44),
      child: Center(child: Text('Sin entregas')),
    ),
    conBusqueda: true,
  );
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.copia, this.folio);

  final Copia copia;
  final Folio folio;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Tarjeta([
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                folio.empresa,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            Etiqueta(folio.estatus),
          ],
        ),
        Dato('Obra', folio.obra ?? 'Sin obra'),
      ]),
      const SizedBox(height: 14),
      Tarjeta([
        const Titulo('Productos'),
        for (final p in folio.partidas)
          Avance(
            nombre: p.descripcion,
            pedido: p.pedido,
            entregado: p.entregado,
            cancelado: p.cancelado,
            estatus: p.estatus,
          ),
      ]),
      const SizedBox(height: 14),
      const Titulo('Comprobantes'),
      const SizedBox(height: 8),
      Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            ...ListTile.divideTiles(
              color: linea,
              tiles: [
                for (final (i, e) in folio.entregas.indexed)
                  _comprobante(context, i + 1, e),
              ],
            ),
          ],
        ),
      ),
    ],
  );

  Widget _comprobante(BuildContext context, int numero, EntregaHecha entrega) {
    final detalle = [
      if (entrega.fecha case final fecha?) fechaYHora(fecha),
      ?entrega.recibe,
    ].join(' · ');
    return switch (entrega.comprobante) {
      final ruta? => ArchivoPdf(
        key: ValueKey(ruta),
        nombre: '${folio.folio} Comprobante $numero.pdf',
        detalle: detalle,
        pedir: () => copia.comprobante(ruta),
        enLista: true,
      ),
      null => ListTile(
        title: Text('Entrega $numero'),
        subtitle: Text(
          '$detalle · Sin comprobante',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    };
  }
}
