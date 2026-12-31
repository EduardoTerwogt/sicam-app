import 'package:material_ui/material_ui.dart';

import '../cotizador/campos.dart';
import '../cotizador/cotizar.dart';
import '../estilo.dart';
import '../etiqueta.dart';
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, espacio) {
      final ancha = espacio.maxWidth >= anchoDeEscritorio;
      return ListenableBuilder(
        listenable: _copia,
        builder: (context, _) {
          if (_copia.folios == null) return SinCopia(_copia);
          final rentas = _copia.rentas;
          // Se fija desde el principio: al cambiar su estatus, cambia de lugar en la lista.
          if (ancha && _buscar(_elegida) == null) {
            _elegida = rentas.firstOrNull?.partida;
          }
          final elegida = ancha ? _buscar(_elegida) : null;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _copia.actualizar,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.all(16),
                          children: [
                            if (rentas.isEmpty)
                              const _SinRentas()
                            else
                              _lista(rentas, elegida, ancha),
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
              ),
              if (elegida != null)
                SizedBox(
                  width: 400,
                  child: _Detalle(
                    _copia,
                    elegida,
                    key: ValueKey(elegida.partida),
                  ),
                ),
            ],
          );
        },
      );
    },
  );

  Widget _lista(List<Renta> rentas, Renta? elegida, bool ancha) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        if (ancha) const _Encabezado(),
        ...ListTile.divideTiles(
          color: linea,
          tiles: [
            for (final r in rentas)
              ancha
                  ? _Fila(
                      r,
                      elegida: r == elegida,
                      alTocar: () => setState(() => _elegida = r.partida),
                    )
                  : ListTile(
                      title: Text(
                        r.equipo,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Text(
                            '${r.empresa} · ${r.folio}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [_Restan(r), Etiqueta(r.estatus)],
                          ),
                        ],
                      ),
                      trailing: const Icon(
                        Icons.chevron_right,
                        color: textoSuave,
                      ),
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

/// Las columnas de la tabla de escritorio.
class _Columnas extends StatelessWidget {
  const _Columnas(this.celdas, {required this.alto});

  final double alto;
  final List<Widget> celdas;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: alto),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    child: Row(
      spacing: 14,
      children: [
        for (final (i, celda) in celdas.indexed)
          Expanded(flex: i < 2 ? 3 : 2, child: celda),
      ],
    ),
  );
}

class _Encabezado extends StatelessWidget {
  const _Encabezado();

  @override
  Widget build(BuildContext context) => _Columnas([
    for (final t in const ['Equipo', 'Empresa y obra', 'Vence', 'Estatus'])
      Text(t, style: Theme.of(context).textTheme.bodySmall),
  ], alto: 38);
}

class _Fila extends StatelessWidget {
  const _Fila(this.renta, {required this.elegida, required this.alTocar});

  final Renta renta;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: elegida,
    child: Material(
      color: elegida ? const Color(0xFFEEF5F6) : Colors.white,
      child: InkWell(
        onTap: alTocar,
        child: _Columnas([
          Text(
            renta.equipo,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(renta.empresa),
              Text(
                renta.obra ?? 'Sin obra',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          Align(alignment: Alignment.centerLeft, child: _Restan(renta)),
          Text(renta.estatus),
        ], alto: 50),
      ),
    ),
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
          ? (rojoClaro, rojo)
          : dias <= 3
          ? (ambarClaro, ambar)
          : null,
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
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Tarjeta([
          Text(r.equipo, style: const TextStyle(fontWeight: FontWeight.w500)),
          Dato('Empresa', r.empresa),
          Dato('Obra', r.obra ?? 'Sin obra'),
          Dato('Folio', r.folio),
          if (r.cantidad > 0)
            Dato('Cantidad', escribirNumero(r.cantidad.toDouble())),
          Dato('Entrega', r.entrega == null ? 'Sin fecha' : fecha(r.entrega!)),
          Dato('Plazo', r.plazo),
          if (r.vence case final dia?) Dato('Vence', fecha(dia)),
          Align(alignment: Alignment.centerRight, child: _Restan(r)),
        ]),
        const SizedBox(height: 14),
        const Titulo('Estatus'),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          child: RadioGroup<String>(
            groupValue: elegido,
            onChanged: (valor) => setState(() => _nuevo = valor),
            child: Column(
              children: [
                ...ListTile.divideTiles(
                  color: linea,
                  tiles: [
                    for (final e in estatusDeRenta)
                      RadioListTile(
                        value: e,
                        enabled: !_guardando,
                        controlAffinity: ListTileControlAffinity.trailing,
                        title: Text(e),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _guardando || elegido == r.estatus ? null : _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
