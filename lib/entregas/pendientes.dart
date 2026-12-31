import 'package:material_ui/material_ui.dart';

import '../cotizador/cotizar.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import 'copia.dart';
import 'por_enviar.dart';
import 'registrar.dart';

/// Lo que falta entregar. Se consulta también sin señal.
class Pendientes extends StatefulWidget {
  const Pendientes(this.copia, {super.key});

  final Copia copia;

  @override
  State<Pendientes> createState() => _PendientesState();
}

class _PendientesState extends State<Pendientes> {
  String? _elegido;

  Copia get _copia => widget.copia;

  static Folio? _buscar(List<Folio> folios, String? folio) =>
      folios.where((f) => f.folio == folio).firstOrNull;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, espacio) {
      final ancha = espacio.maxWidth >= anchoDeEscritorio;
      return ListenableBuilder(
        listenable: _copia,
        builder: (context, _) {
          final folios = _copia.folios
              ?.where((f) => f.pendientes.isNotEmpty)
              .toList();
          if (folios == null) return _sinCopia();
          final elegido = !ancha
              ? null
              : _elegido == null
              ? folios.firstOrNull
              : _buscar(folios, _elegido);
          final lista = Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _copia.actualizar,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (folios.isEmpty)
                        const _TodoEntregado()
                      else
                        _lista(folios, elegido, ancha),
                    ],
                  ),
                ),
              ),
              // Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
              SafeArea(
                top: false,
                child: Column(children: [PorEnviar(_copia), _Aviso(_copia)]),
              ),
            ],
          );
          if (!ancha || folios.isEmpty) return lista;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: lista),
              SizedBox(
                width: 400,
                child: elegido == null
                    ? const _TodoEntregado()
                    : _Detalle(_copia, elegido, key: ValueKey(elegido.folio)),
              ),
            ],
          );
        },
      );
    },
  );

  Widget _sinCopia() => Center(
    child: _copia.aviso == null
        ? const CircularProgressIndicator()
        : Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(_copia.aviso!, style: const TextStyle(color: rojo)),
              TextButton(
                onPressed: _copia.actualizar,
                child: const Text('Reintentar'),
              ),
            ],
          ),
  );

  Widget _lista(List<Folio> folios, Folio? elegido, bool ancha) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        ...ListTile.divideTiles(
          color: linea,
          tiles: [
            for (final f in folios)
              ListTile(
                title: Text(
                  '${f.folio} · ${f.empresa}',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      f.obra ?? 'Sin obra',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (f.estatus != 'Pendiente') Etiqueta(f.estatus),
                  ],
                ),
                trailing: ancha
                    ? null
                    : const Icon(Icons.chevron_right, color: textoSuave),
                selected: f == elegido,
                selectedTileColor: const Color(0xFFEEF5F6),
                selectedColor: texto,
                onTap: () {
                  setState(() => _elegido = f.folio);
                  if (!ancha) _abrir(f);
                },
              ),
          ],
        ),
      ],
    ),
  );

  /// Sigue al día mientras está abierta: el folio puede entregarse o cambiar.
  void _abrir(Folio folio) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(folio.folio)),
        body: ListenableBuilder(
          listenable: _copia,
          builder: (context, _) {
            final actual = _buscar(_copia.folios!, folio.folio);
            return actual == null || actual.pendientes.isEmpty
                ? const _TodoEntregado()
                : _Detalle(_copia, actual);
          },
        ),
      ),
    ),
  );
}

/// Qué tan reciente es lo que se ve, solo si no se pudo actualizar.
class _Aviso extends StatelessWidget {
  const _Aviso(this.copia);

  final Copia copia;

  @override
  Widget build(BuildContext context) {
    final aviso = copia.aviso;
    if (aviso == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 10,
          children: [
            const Icon(Icons.cloud_off, size: 18, color: textoSuave),
            Expanded(
              child: Text(
                '$aviso · Datos de ${_hora(copia.recibida!)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _hora(DateTime cuando) {
  String dos(int n) => '$n'.padLeft(2, '0');
  final hora = '${dos(cuando.hour)}:${dos(cuando.minute)}';
  return DateUtils.isSameDay(cuando, DateTime.now())
      ? hora
      : '${dos(cuando.day)}/${dos(cuando.month)} $hora';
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
  const _Detalle(this.copia, this.folio, {super.key});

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
