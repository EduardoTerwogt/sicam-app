import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../estilo.dart';
import 'copia.dart';
import 'entrega.dart';

/// Cuánto falta por enviar. Tocarlo dice qué es. Si no falta nada, no aparece.
class PorEnviar extends StatelessWidget {
  const PorEnviar(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: copia,
    builder: (context, _) {
      final faltan = copia.porEnviar.length;
      if (faltan == 0) return const SizedBox.shrink();
      final fallo = copia.porEnviar.any((e) => e.error != null);
      return TextButton(
        style: TextButton.styleFrom(
          foregroundColor: fallo ? rojo : textoSuave,
          backgroundColor: fallo ? rojoClaro : null,
        ),
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          builder: (_) => _Lista(copia),
        ),
        child: Semantics(
          liveRegion: true,
          child: Text(
            copia.enviando ? 'Enviando $faltan' : '$faltan por enviar',
          ),
        ),
      );
    },
  );
}

class _Lista extends StatelessWidget {
  const _Lista(this.copia);

  final Copia copia;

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
              title: Text('${envio.datos['folio']} · Entrega'),
              subtitle: Text(
                envio.error ??
                    fechaYHora(
                      DateTime.parse(envio.datos['fecha'] as String).toLocal(),
                    ),
                style: TextStyle(
                  fontSize: 13,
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

/// Si falta enviar algo, lo dice antes de salir: se manda hasta que esta persona vuelva.
Future<bool> puedeSalir(BuildContext context, Copia copia) async =>
    copia.porEnviar.isEmpty ||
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

/// Avisa que dos personas entregaron lo mismo, hasta que alguien lo atienda.
class Repetidas extends StatelessWidget {
  const Repetidas(this.copia, {super.key});

  final Copia copia;

  Future<void> _atender(BuildContext context, Repetida repetida) async {
    final avisos = ScaffoldMessenger.of(context);
    try {
      await Supabase.instance.client
          .rpc<void>('atender_aviso', params: {'aviso': repetida.id})
          .timeout(const Duration(seconds: 15));
      await copia.actualizar();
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
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: copia,
    builder: (context, _) => Column(
      children: [
        for (final r in copia.repetidas)
          Card(
            key: ValueKey(r.id),
            color: ambarClaro,
            margin: const EdgeInsets.only(bottom: 14),
            child: ListTile(
              title: Text(
                '${r.folio} · Se entregó de más',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              subtitle: Text(r.detalle, style: const TextStyle(fontSize: 13)),
              trailing: TextButton(
                onPressed: () => _atender(context, r),
                child: const Text('Entendido'),
              ),
            ),
          ),
      ],
    ),
  );
}
