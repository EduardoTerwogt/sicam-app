import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
import 'comprobante.dart' show rutaDeEntrega;
import 'copia.dart';
import 'lista.dart';
import 'registrar.dart';

/// Lo que falta entregar.
class Pendientes extends StatelessWidget {
  const Pendientes(this.copia, {super.key});

  final Copia copia;

  void _entregar(BuildContext context, Folio folio) {
    // Un aviso del comprobante anterior taparía "Siguiente".
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: rutaDeEntrega,
        builder: (_) => Registrar(copia, folio),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListaDeFolios(
    copia,
    cuales: (f) => f.pendientes.isNotEmpty,
    detalle: _Detalle.new,
    // Donde hay cámara se registra directo; en escritorio solo se consulta.
    alTocar: puedeEntregar ? _entregar : null,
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
          Icon(Icons.check_circle_outline, size: 36, color: listo),
          Text('Todo entregado', style: negrita),
        ],
      ),
    ),
  );
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.folio);

  final Folio folio;

  @override
  Widget build(BuildContext context) => DetalleDeEntregas(
    folio,
    datos: [
      if (folio.contacto case final contacto?) ('Contacto', contacto),
      if (folio.telefono case final telefono?) ('Teléfono', telefono),
    ],
    listas: [
      (
        titulo: 'Pendientes de entregar',
        ya: false,
        productos: folio.porEntregar,
      ),
      (titulo: 'Ya entregado', ya: true, productos: folio.entregados),
    ],
  );
}
