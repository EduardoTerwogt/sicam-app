import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'cotizador/folios.dart';
import 'cotizador/sin_senal.dart';
import 'entregas/copia.dart';
import 'entregas/envio.dart';
import 'entregas/por_enviar.dart';
import 'estilo.dart';
import 'menu.dart';
import 'tabla.dart';
import 'teclado.dart';

/// Lo primero que se ve en el celular: los módulos. El operador no cotiza ni ve folios.
class Inicio extends StatelessWidget {
  const Inicio(this.copia, {super.key, required this.vende});

  final Copia copia;
  final bool vende;

  @override
  Widget build(BuildContext context) => _ConAvisos(
    copia,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (vende) ...[
          nuevaCotizacion(context, copia),
          const SizedBox(height: 16),
        ],
        Renglones([
          for (final modulo in [
            ...modulosDeEntregas,
            if (vende) ...[folios, ...catalogos, usuarios],
          ])
            ListTile(
              minTileHeight: 64,
              leading: IconoDeModulo(modulo.icono, modulo.color, lado: 32),
              title: Text(modulo.titulo, style: negrita),
              trailing: const Icon(Icons.chevron_right, color: acento),
              onTap: () => Navigator.push(context, rutaDe(modulo, copia)),
            ),
        ]),
        ListenableBuilder(
          listenable: copia,
          builder: (context, _) {
            final cotizaciones = copia.porEnviar.where((e) => e.esCotizacion);
            if (cotizaciones.isEmpty) return const SizedBox();
            return Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SeccionDeDetalle('Por enviar', [
                for (final envio in cotizaciones)
                  ListTile(
                    title: Text(tituloDe(envio), style: negrita),
                    subtitle: Text(envio.error ?? detalleDe(envio)),
                  ),
              ]),
            );
          },
        ),
      ],
    ),
  );
}

/// Con el menú a la izquierda, los últimos folios.
class InicioDeEscritorio extends StatelessWidget {
  const InicioDeEscritorio(this.copia, this.recorrido, {super.key});

  final Copia copia;
  final Recorrido recorrido;

  @override
  Widget build(BuildContext context) => _ConAvisos(
    copia,
    child: Padding(
      padding: margenDeEscritorio,
      child: Align(
        alignment: Alignment.topCenter,
        child: TarjetaConCabecera(
          titulo: 'Últimos folios',
          cabecera: TextButton(
            style: botonSinFondo,
            onPressed: () => Navigator.push(context, rutaDe(folios, copia)),
            child: const Text('Ver todos'),
          ),
          // Al regresar pueden ser otros.
          child: ListenableBuilder(
            listenable: recorrido,
            builder: (context, _) => UltimosFolios(
              key: ValueKey(recorrido.vueltas),
              alAbrir: (folio) => Navigator.push(
                context,
                rutaDe(folios, copia, pantalla: Folios(copia, abierto: folio)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
class _ConAvisos extends StatelessWidget {
  const _ConAvisos(this.copia, {required this.child});

  final Copia copia;
  final Widget child;

  Future<void> _corregir(BuildContext context, Envio envio) async {
    final avisos = ScaffoldMessenger.of(context);
    String? motivo;
    try {
      motivo = await corregirEnvio(copia, envio);
    } catch (error, pila) {
      debugPrint('Corregir: $error\n$pila');
      motivo = 'No se pudo abrir. Intenta de nuevo.';
    }
    if (motivo != null) return avisar(avisos, motivo);
    if (!context.mounted) return;
    unawaited(Navigator.push(context, rutaDe(cotizacionNueva, copia)));
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: child),
      SafeArea(
        top: false,
        child: PorEnviar(copia, alCorregir: (e) => _corregir(context, e)),
      ),
    ],
  );
}
