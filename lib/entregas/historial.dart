import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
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
    vacio: const Vacio('Sin entregas'),
    conBusqueda: true,
  );
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.copia, this.folio);

  final Copia copia;
  final Folio folio;

  @override
  Widget build(BuildContext context) {
    final ultima = folio.entregas.last;
    return DetalleDeEntregas(
      folio,
      datos: [
        for (final (nombre, valor) in [
          (
            'Fecha de entrega',
            ultima.fecha == null ? null : fechaYHora(ultima.fecha!),
          ),
          ('Entregado a', ultima.recibe),
          ('Teléfono', ultima.telefono),
          ('Comentarios', ultima.comentarios),
        ])
          if (valor != null && valor.trim().isNotEmpty) (nombre, valor),
      ],
      listas: [
        (
          titulo: 'Productos entregados',
          ya: false,
          productos: folio.entregados,
        ),
        (
          titulo: 'Pendientes de entregar',
          ya: false,
          productos: folio.porEntregar,
        ),
      ],
      comprobantes: [
        for (final (i, e) in folio.entregas.indexed)
          _comprobante(context, i + 1, e),
      ],
    );
  }

  Widget _comprobante(BuildContext context, int numero, EntregaHecha entrega) {
    final comentarios = entrega.comentarios?.trim() ?? '';
    final detalle = [
      if (entrega.fecha case final fecha?) fechaYHora(fecha),
      ?entrega.recibe,
      // El de la última ya está arriba.
      if (comentarios.isNotEmpty && entrega != folio.entregas.last) comentarios,
      if (entrega.comprobante == null) 'Sin comprobante',
    ].join(' · ');
    final escritorio = enEscritorio(context);
    return switch (entrega.comprobante) {
      final ruta? => ArchivoPdf(
        key: ValueKey(ruta),
        nombre: '${folio.folio} Comprobante $numero.pdf',
        titulo: 'Comprobante $numero.pdf',
        enlace: escritorio ? 'Comprobante $numero.pdf · $detalle' : null,
        detalle: detalle,
        pedir: () => copia.comprobante(ruta),
        enLista: true,
      ),
      null when escritorio => Text('Entrega $numero · $detalle'),
      null => ListTile(
        title: Text('Entrega $numero', style: negrita),
        subtitle: Text(detalle),
      ),
    };
  }
}
