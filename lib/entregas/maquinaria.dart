import 'package:material_ui/material_ui.dart';

import '../barra.dart';
import '../campo.dart';
import '../cotizador/campos.dart';
import '../cotizador/guardar.dart' show NoGuardado;
import '../deshacer.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
import '../teclado.dart';
import 'copia.dart';
import 'entrega.dart';
import 'lista.dart';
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
  final _busca = TextEditingController();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Copia get _copia => widget.copia;

  static Renta? _buscar(List<Renta> rentas, String? partida) =>
      rentas.where((r) => r.partida == partida).firstOrNull;

  List<Renta> get _encontradas => [
    for (final r in _copia.rentas)
      if (coincide(_busca.text, [r.equipo, r.folio, r.empresa, ?r.obra])) r,
  ];

  Widget get _campo => CampoDeBusqueda(
    _busca,
    alCambiar: (_) => setState(() {
      // Igual que en las demás listas: lo que la búsqueda quita se cierra.
      if (_buscar(_encontradas, _elegida) == null) _elegida = null;
    }),
  );

  Widget get _nada => _busca.text.trim().isEmpty ? _sinRentas : sinResultados;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _copia,
    builder: (context, _) {
      if (_copia.folios == null) return SinCopia(_copia);
      final rentas = _encontradas;
      final elegida = _buscar(rentas, _elegida);
      return ConDetalle(
        tabla: ConAvisos(
          _copia,
          child: enEscritorio(context)
              ? _tabla(rentas, elegida)
              : _enCelular(rentas),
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
      cabecera: _campo,
      child: RefreshIndicator(
        onRefresh: _copia.actualizar,
        child: Tabla(
          columnas: [
            columna('Equipo', 4, alReducir: true),
            columna('Empresa', 4),
            columna('Obra', 4),
            columna('Vence', 3, alReducir: true),
            columna('Estatus', 3),
          ],
          deProductos: true,
          vacio: _nada,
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
    ),
  );

  Widget _enCelular(List<Renta> rentas) => Column(
    children: [
      Padding(padding: margenDeBusqueda, child: _campo),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _copia.actualizar,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [rentas.isEmpty ? _nada : _tarjetas(rentas)],
          ),
        ),
      ),
    ],
  );

  Widget _tarjetas(List<Renta> rentas) => Renglones([
    for (final r in rentas)
      ListTile(
        title: Text(r.equipo),
        subtitle: Text('${r.empresa} · ${r.folio} · ${r.estatus}'),
        trailing: AlFinal([_Restan(r)]),
        onTap: () => _abrir(r.partida),
      ),
  ]);

  /// Sigue al día mientras está abierta.
  void _abrir(String partida) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: barra(context, 'Maquinaria'),
        body: ListenableBuilder(
          listenable: _copia,
          builder: (context, _) => switch (_buscar(_copia.rentas, partida)) {
            final renta? => _Detalle(
              _copia,
              renta,
              alGuardar: () => Navigator.pop(context),
            ),
            null => _sinRentas,
          },
        ),
      ),
    ),
  );
}

const _sinRentas = Vacio('Sin equipo en renta');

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

  @override
  void dispose() {
    cambios.olvidar(this);
    super.dispose();
  }

  void _elegir(String estatus) {
    if (_guardando || estatus == (_nuevo ?? widget.renta.estatus)) return;
    cambios.anotarValor(
      this,
      _nuevo,
      leer: () => _nuevo,
      poner: (anterior) => setState(() => _nuevo = anterior),
    );
    setState(() => _nuevo = estatus);
  }

  /// Regresa de [ahora] a [antes], ya guardado. Si otra persona lo cambió, no lo toca.
  static Paso _volver(Copia copia, Renta renta, String ahora, String antes) =>
      Paso(nombre: 'Estatus de ${renta.equipo}', () async {
        final actual = _MaquinariaState._buscar(copia.rentas, renta.partida);
        if (actual?.estatus != ahora) {
          throw NoGuardado(
            '${renta.folio}: el estatus cambió después. No se deshizo.',
          );
        }
        await copia.encolar(
          actual!.cambiarA(
            antes,
            vigente: copia.ultimoCambio('guardar_estatus', renta.partida),
          ),
        );
        return _volver(copia, renta, antes, ahora);
      });

  Future<void> _guardar() async {
    final avisos = ScaffoldMessenger.of(context);
    final _Detalle(:copia, :renta) = widget;
    final nuevo = _nuevo!;
    setState(() => _guardando = true);
    var aviso = 'Estatus guardado';
    try {
      await copia.encolar(renta.cambiarA(nuevo));
      cambios
        ..olvidar(this)
        ..anotar(_volver(copia, renta, nuevo, renta.estatus));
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
      ..showSnackBar(SnackBar(content: Text(aviso)));
    if (mounted) setState(() => _guardando = false);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.renta;
    final elegido = _nuevo ?? r.estatus;
    return ConFlechas(
      enDetalle: true,
      mover: (pasos) => _elegir(
        estatusDeRenta[(estatusDeRenta.indexOf(elegido) + pasos).clamp(
          0,
          estatusDeRenta.length - 1,
        )],
      ),
      child: ListaDeDetalle([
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
              onTap: () => _elegir(e),
            ),
        ]),
        Accion(
          FilledButton(
            onPressed: _guardando || elegido == r.estatus ? null : _guardar,
            child: const Text('Guardar'),
          ),
        ),
      ]),
    );
  }
}
