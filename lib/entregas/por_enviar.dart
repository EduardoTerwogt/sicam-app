import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../cotizador/calculos.dart' show pesos;
import '../estilo.dart';
import 'copia.dart';
import 'entrega.dart';
import 'envio.dart';

/// Cuánto falta por enviar, con el detalle al tocarlo, y qué se entregó de más. Si no hay
/// nada que decir, no aparece.
class PorEnviar extends StatelessWidget {
  const PorEnviar(this.copia, {super.key, this.alCorregir});

  final Copia copia;

  /// Con una cotización que la base no aceptó.
  final ValueChanged<Envio>? alCorregir;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: copia,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (copia.porEnviar.isNotEmpty) _faltan(context),
        if (copia.deOtros > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'De otra persona: ${copia.deOtros} por enviar. Se envía cuando entre aquí.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (copia.repetidas.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 200),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final r in copia.repetidas)
                  _Repetida(copia, r, key: ValueKey(r.id)),
              ],
            ),
          ),
      ],
    ),
  );

  Widget _faltan(BuildContext context) {
    final faltan = copia.porEnviar.length;
    final fallo = copia.porEnviar.any((e) => e.error != null);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: TextButton.icon(
        style: TextButton.styleFrom(
          alignment: Alignment.centerLeft,
          foregroundColor: fallo ? rojo : textoSuave,
          backgroundColor: fallo ? rojoClaro : null,
        ),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          builder: (_) => _Lista(copia, alCorregir),
        ),
        icon: const Icon(Icons.cloud_upload_outlined, size: 18),
        label: Semantics(
          liveRegion: true,
          child: Text(
            copia.enviando ? 'Enviando $faltan' : '$faltan por enviar',
          ),
        ),
      ),
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista(this.copia, this.alCorregir);

  final Copia copia;
  final ValueChanged<Envio>? alCorregir;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListenableBuilder(
      listenable: copia,
      builder: (context, _) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            copia.porEnviar.isEmpty ? 'Todo enviado' : 'Por enviar',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final envio in copia.porEnviar)
            ListTile(
              contentPadding: EdgeInsets.zero,
              trailing: switch (alCorregir) {
                final corregir?
                    when envio.esCotizacion && envio.error != null =>
                  TextButton(
                    onPressed: copia.enviando
                        ? null
                        : () {
                            Navigator.pop(context);
                            corregir(envio);
                          },
                    child: const Text('Corregir'),
                  ),
                _ => null,
              },
              title: Text(
                envio.esCotizacion
                    ? tituloDe(envio)
                    : '${envio.datos['folio']} · ${envio.nombre}',
              ),
              subtitle: Text(
                envio.error ??
                    (envio.esCotizacion ? '${detalleDe(envio)} · ' : '') +
                        fechaYHora(
                          DateTime.parse(envio.datos['fecha'] as String)
                              .toLocal(),
                        ),
                style: TextStyle(
                  color: envio.error == null ? textoSuave : rojo,
                ),
              ),
            ),
          if (copia.porEnviar.isNotEmpty) ...[
            const SizedBox(height: 14),
            FilledButton(
              onPressed: copia.enviando ? null : copia.enviar,
              child: Text(copia.enviando ? 'Enviando…' : 'Enviar ahora'),
            ),
          ],
        ],
      ),
    ),
  );
}

/// De una cotización por enviar; sin folio si se asigna al volver la señal.
String tituloDe(Envio envio) => [
  ?envio.datos['folio'],
  (envio.datos['empresa'] as Map)['nombre'],
].join(' · ');
String detalleDe(Envio envio) =>
    '${envio.nombre} · ${pesos(envio.datos['total'] as num)}';

/// Las cotizaciones por enviar llevan clientes y precios: mientras haya, no se sale.
Future<bool> _quedanCotizaciones(BuildContext context, Copia copia) async {
  if (!copia.porEnviar.any((e) => e.esCotizacion)) return false;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Hay cotizaciones por enviar'),
      content: const Text('Podrás salir cuando se envíen.'),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );
  return true;
}

/// Si falta enviar algo, lo dice antes de salir: se manda hasta que esta persona vuelva.
Future<bool> puedeSalir(BuildContext context, Copia copia) async {
  if (await _quedanCotizaciones(context, copia) || !context.mounted) {
    return false;
  }
  return copia.porEnviar.isEmpty ||
      await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text('${copia.porEnviar.length} por enviar'),
              content: const Text('Se enviará cuando vuelvas a entrar aquí.'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Salir'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Quedarme'),
                ),
              ],
            ),
          ) ==
          true;
}

/// Dos personas entregaron lo mismo. Se queda hasta que alguien lo atienda.
class _Repetida extends StatelessWidget {
  const _Repetida(this.copia, this.repetida, {super.key});

  final Copia copia;
  final Repetida repetida;

  Future<void> _atender(BuildContext context) async {
    final avisos = ScaffoldMessenger.of(context);
    try {
      await Supabase.instance.client
          .rpc<void>('atender_aviso', params: {'aviso': repetida.id})
          .timeout(const Duration(seconds: 15));
      await copia.actualizarDeNuevo();
    } catch (error, pila) {
      debugPrint('Atender aviso: $error\n$pila');
      avisos
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              sinConexion(error)
                  ? 'Sin conexión. Intenta de nuevo.'
                  : 'No se guardó. Intenta de nuevo.',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    color: ambarClaro,
    margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: ListTile(
      title: Text('${repetida.folio} · Se entregó de más', style: negrita),
      subtitle: Text(repetida.detalle),
      trailing: TextButton(
        onPressed: () => _atender(context),
        child: const Text('Entendido'),
      ),
    ),
  );
}
