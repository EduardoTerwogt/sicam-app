import 'package:material_ui/material_ui.dart';

import '../cotizador/cotizar.dart' show Titulo;
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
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
          Icon(Icons.check_circle_outline, size: 36, color: listo),
          Text('Todo entregado', style: negrita),
        ],
      ),
    ),
  );
}

class _Detalle extends StatelessWidget {
  const _Detalle(this.copia, this.folio);

  final Copia copia;
  final Folio folio;

  void _entregar(BuildContext context) {
    // Un aviso del comprobante anterior taparía "Siguiente".
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => Registrar(copia, folio)),
    );
  }

  @override
  Widget build(BuildContext context) => ListaDeDetalle([
    Ficha(
      titulo: folio.folio,
      bajo: folio.empresa,
      estatus: [Etiqueta(folio.estatus)],
      datos: [
        ('Obra', folio.obra ?? 'Sin obra'),
        if (folio.contacto case final contacto?) ('Contacto', contacto),
        if (folio.telefono case final telefono?) ('Teléfono', telefono),
      ],
    ),
    Tarjeta([
      const Titulo('Productos'),
      for (final p in folio.pendientes)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.descripcion),
            Text(p.loPendiente, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
    ]),
    if (puedeEntregar)
      Accion(
        FilledButton(
          onPressed: () => _entregar(context),
          child: const Text('Registrar entrega'),
        ),
      ),
  ]);
}
