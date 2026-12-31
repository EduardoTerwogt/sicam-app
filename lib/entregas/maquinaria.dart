import 'package:material_ui/material_ui.dart';

import '../cotizador/campos.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
import 'copia.dart';
import 'entrega.dart';
import 'lista.dart';
import 'por_enviar.dart';
import 'renta.dart';

/// El equipo entregado en renta, cuándo vence y su estatus. También sin señal.
class Maquinaria extends StatefulWidget {
  const Maquinaria(this.copia, {super.key});

  final Copia copia;

  @override
  State<Maquinaria> createState() => _MaquinariaState();
}

class _MaquinariaState extends State<Maquinaria> {
  String? _elegida;

  Copia get _copia => widget.copia;

  Renta? _buscar(String? partida) =>
      _copia.rentas.where((r) => r.partida == partida).firstOrNull;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _copia,
    builder: (context, _) {
      if (_copia.folios == null) return SinCopia(_copia);
      final rentas = _copia.rentas;
      final elegida = _buscar(_elegida);
      return ConDetalle(
        tabla: Column(
          children: [
            Expanded(
              child: RefreshIndicator(
                onRefresh: _copia.actualizar,
                child: enEscritorio(context)
                    ? _tabla(rentas, elegida)
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          if (rentas.isEmpty)
                            const _SinRentas()
                          else
                            _tarjetas(rentas),
                        ],
                      ),
              ),
            ),
            // Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
            SafeArea(
              top: false,
              child: Column(
                children: [PorEnviar(_copia), AvisoDeSenal(_copia)],
              ),
            ),
          ],
        ),
        detalle: elegida == null
            ? null
            : _Detalle(_copia, elegida, key: ValueKey(elegida.partida)),
        alCerrar: () => setState(() => _elegida = null),
      );
    },
  );

  Widget _tabla(List<Renta> rentas, Renta? elegida) => Align(
    alignment: Alignment.topCenter,
    child: TarjetaConCabecera(
      child: Tabla(
        columnas: const ['Equipo', 'Empresa y obra', 'Vence', 'Estatus'],
        deProductos: true,
        vacio: const _SinRentas(),
        elegida: elegida?.partida,
        alTocar: (partida) => setState(
          () => _elegida = partida == elegida?.partida ? null : partida,
        ),
        filas: [
          for (final r in rentas)
            (
              clave: r.partida,
              titulo: r.equipo,
              fecha: null,
              empresa: r.empresa,
              obra: r.obra ?? 'Sin obra',
              estatus: [_Restan(r)],
              ultimo: Text(r.estatus),
            ),
        ],
      ),
    ),
  );

  Widget _tarjetas(List<Renta> rentas) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        ...ListTile.divideTiles(
          color: linea,
          tiles: [
            for (final r in rentas)
              ListTile(
                title: Text(r.equipo),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text('${r.empresa} · ${r.folio}'),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [_Restan(r), Etiqueta(r.estatus)],
                    ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right, color: acento),
                onTap: () => _abrir(r.partida),
              ),
          ],
        ),
      ],
    ),
  );

  /// Sigue al día mientras está abierta.
  void _abrir(String partida) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Maquinaria')),
        body: ListenableBuilder(
          listenable: _copia,
          builder: (context, _) => switch (_buscar(partida)) {
            final renta? => _Detalle(
              _copia,
              renta,
              alGuardar: () => Navigator.pop(context),
            ),
            null => const _SinRentas(),
          },
        ),
      ),
    ),
  );
}

class _SinRentas extends StatelessWidget {
  const _SinRentas();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 44),
    child: Center(child: Text('Sin equipo en renta')),
  );
}

/// Los días que quedan. En rojo si ya venció y en amarillo si faltan 3 o menos.
class _Restan extends StatelessWidget {
  const _Restan(this.renta);

  final Renta renta;

  @override
  Widget build(BuildContext context) {
    if (renta.vence == null) return const Etiqueta('Sin fecha de entrega');
    final dias = renta.diasRestantes(DateTime.now());
    if (dias == null) return const Etiqueta('Sin pendientes');
    return Etiqueta(
      switch (dias) {
        0 => 'Vence hoy',
        1 => 'Queda 1 día',
        -1 => 'Venció hace 1 día',
        > 0 => 'Quedan $dias días',
        _ => 'Venció hace ${-dias} días',
      },
      colores: dias < 0
          ? enRojo
          : dias <= 3
          ? enAmbar
          : enVerde,
    );
  }
}

class _Detalle extends StatefulWidget {
  const _Detalle(this.copia, this.renta, {super.key, this.alGuardar});

  final Copia copia;
  final Renta renta;
  final VoidCallback? alGuardar;

  @override
  State<_Detalle> createState() => _DetalleState();
}

class _DetalleState extends State<_Detalle> {
  /// Lo elegido sin guardar.
  String? _nuevo;
  bool _guardando = false;

  Future<void> _guardar() async {
    final avisos = ScaffoldMessenger.of(context);
    setState(() => _guardando = true);
    var aviso = 'Estatus guardado';
    try {
      await widget.copia.encolar(widget.renta.cambiarA(_nuevo!));
      _nuevo = null;
      // Si justo estaba saliendo, no cierra también la lista.
      if (mounted && ModalRoute.of(context)!.isCurrent) {
        widget.alGuardar?.call();
      }
    } catch (error, pila) {
      debugPrint('Guardar estatus: $error\n$pila');
      aviso = 'No se pudo guardar en este equipo. Intenta de nuevo.';
    }
    avisos
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(aviso), behavior: SnackBarBehavior.floating),
      );
    if (mounted) setState(() => _guardando = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.renta;
    final elegido = _nuevo ?? r.estatus;
    return ListaDeDetalle([
      Ficha(
        titulo: r.equipo,
        estatus: [_Restan(r)],
        datos: [
          ('Empresa', r.empresa),
          ('Obra', r.obra ?? 'Sin obra'),
          ('Folio', r.folio),
          if (r.cantidad > 0)
            ('Cantidad', escribirNumero(r.cantidad.toDouble())),
          ('Entrega', r.entrega == null ? 'Sin fecha' : fecha(r.entrega!)),
          ('Plazo', r.plazo),
          if (r.vence case final dia?) ('Vence', fecha(dia)),
        ],
      ),
      SeccionDeDetalle('Estatus', [
        for (final e in estatusDeRenta)
          ListTile(
            enabled: !_guardando,
            selected: e == elegido,
            title: Text(e),
            trailing: e == elegido
                ? const Icon(Icons.check, size: 20, color: acento)
                : null,
            onTap: () => setState(() => _nuevo = e),
          ),
      ]),
      Accion(
        FilledButton(
          onPressed: _guardando || elegido == r.estatus ? null : _guardar,
          child: const Text('Guardar'),
        ),
      ),
    ]);
  }
}
