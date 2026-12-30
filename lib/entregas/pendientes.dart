import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
import '../etiqueta.dart';
import 'copia.dart';

/// Desde este ancho el detalle va a la derecha; con menos, en su propia pantalla.
const _anchoDeDetalle = 1000.0;

/// Lo que falta entregar. Se consulta también sin señal.
class Pendientes extends StatefulWidget {
  const Pendientes({super.key});

  @override
  State<Pendientes> createState() => _PendientesState();
}

class _PendientesState extends State<Pendientes> {
  final _copia = Copia();
  String? _elegido;

  @override
  void dispose() {
    _copia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, espacio) {
      final ancha = espacio.maxWidth >= _anchoDeDetalle;
      return ListenableBuilder(
        listenable: _copia,
        builder: (context, _) {
          final folios = _copia.pendientes;
          if (folios == null) return _sinCopia();
          final lista = RefreshIndicator(
            onRefresh: _copia.actualizar,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                _Aviso(_copia),
                if (folios.isEmpty)
                  const _TodoEntregado()
                else
                  _lista(folios, ancha),
              ],
            ),
          );
          if (!ancha || folios.isEmpty) return lista;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: lista),
              SizedBox(
                width: 400,
                child: _Detalle(_abierto(folios) ?? folios.first),
              ),
            ],
          );
        },
      );
    },
  );

  Folio? _abierto(List<Folio> folios) =>
      folios.where((f) => f.folio == _elegido).firstOrNull;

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

  Widget _lista(List<Folio> folios, bool ancha) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final (i, f) in folios.indexed) ...[
          if (i > 0) const Divider(height: 1, color: linea),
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
            selected: ancha && f == (_abierto(folios) ?? folios.first),
            selectedTileColor: const Color(0xFFEEF5F6),
            selectedColor: texto,
            onTap: () {
              setState(() => _elegido = f.folio);
              if (!ancha) _abrir(f);
            },
          ),
        ],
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
            final actual = _copia.pendientes!
                .where((f) => f.folio == folio.folio)
                .firstOrNull;
            return actual == null ? const _TodoEntregado() : _Detalle(actual);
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
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          spacing: 10,
          children: [
            const Icon(Icons.cloud_off, size: 18, color: textoSuave),
            Expanded(
              child: Text(
                '$aviso · Actualizado ${_hora(copia.recibida!)}',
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
  const _Detalle(this.folio);

  final Folio folio;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                folio.empresa,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              for (final (nombre, dato) in [
                ('Obra', folio.obra ?? 'Sin obra'),
                ('Contacto', folio.contacto),
                ('Teléfono', folio.telefono),
              ])
                if (dato != null)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      Text(nombre, style: const TextStyle(color: textoSuave)),
                      Expanded(child: Text(dato, textAlign: TextAlign.end)),
                    ],
                  ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Card(
        child: Column(
          children: [
            for (final (i, p) in folio.pendientes.indexed) ...[
              if (i > 0) const Divider(height: 1, color: linea),
              ListTile(
                title: Text(p.descripcion),
                subtitle: Text(
                  p.falta == null
                      ? 'Pendiente'
                      : 'Pendientes: ${_piezas(p.falta!)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    ],
  );
}

/// 12 y no 12.0; 2.5 se queda igual.
String _piezas(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
