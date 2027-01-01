import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
import '../nombres_pdf.dart';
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
    tope: 100,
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
      recibio: datosDeEntrega(
        recibe: ultima.recibe,
        fecha: ultima.fecha == null ? null : fechaYHora(ultima.fecha!),
        telefono: ultima.telefono,
        comentarios: ultima.comentarios,
      ),
      abiertas: false,
      listas: [
        (
          titulo: 'Productos entregados',
          tono: Tono.entregado,
          ya: false,
          productos: folio.entregados,
        ),
        (
          titulo: 'Pendientes de entregar',
          tono: Tono.pendiente,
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
    final archivo = switch (entrega.comprobante) {
      final ruta? => ArchivoPdf(
        key: ValueKey(ruta),
        nombre: nombreDeComprobante(
          folio.folio,
          numero,
          completa: numero == folio.entregas.length && folio.pendientes.isEmpty,
        ),
        titulo: 'Comprobante $numero.pdf',
        enlace: escritorio ? 'Comprobante' : null,
        detalle: detalle,
        pedir: () => copia.comprobante(ruta),
        enLista: true,
      ),
      null => null,
    };
    if (escritorio) {
      return RenglonDeArchivo('Entrega $numero', detalle, derecha: [?archivo]);
    }
    return archivo ??
        ListTile(
          title: Text('Entrega $numero', style: negrita),
          subtitle: Text(detalle),
        );
  }
}
