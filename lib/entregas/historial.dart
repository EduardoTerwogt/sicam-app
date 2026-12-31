import 'package:material_ui/material_ui.dart';

import '../avance.dart';
import '../cotizador/cotizar.dart' show Titulo;
import '../estilo.dart';
import '../etiqueta.dart';
import '../pdf.dart';
import '../tabla.dart';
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
  Widget build(BuildContext context) => ListaDeDetalle([
    Ficha(
      titulo: folio.folio,
      bajo: folio.empresa,
      estatus: [Etiqueta(folio.estatus)],
      datos: [('Obra', folio.obra ?? 'Sin obra')],
    ),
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
    SeccionDeDetalle('Comprobantes', [
      for (final (i, e) in folio.entregas.indexed)
        _comprobante(context, i + 1, e),
    ]),
  ]);

  Widget _comprobante(BuildContext context, int numero, EntregaHecha entrega) {
    final detalle = [
      if (entrega.fecha case final fecha?) fechaYHora(fecha),
      ?entrega.recibe,
      if (entrega.comprobante == null) 'Sin comprobante',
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
        title: Text('Entrega $numero', style: negrita),
        subtitle: Text(detalle, style: Theme.of(context).textTheme.bodySmall),
      ),
    };
  }
}
