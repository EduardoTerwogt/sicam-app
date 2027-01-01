import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart' show esCelular;
import '../entregas/copia.dart';
import '../entregas/envio.dart';
import '../estilo.dart';
import '../nombres_pdf.dart';
import '../pdf.dart';
import '../recientes.dart';
import 'calculos.dart';
import 'cotizacion.dart';
import 'cotizar.dart';
import 'guardar.dart';

/// Guarda la cotización, o la versión nueva del folio que se modifica, y regresa la pantalla con su folio.
/// Sin señal, en el celular, una nueva se queda en [copia] y se envía después.
Future<Widget> generar(Cotizacion cotizacion, [Copia? copia]) async {
  // Se toma antes de enviar: la pantalla muestra justo lo que se guardó.
  final (datos, empresa, obra, total) = (
    {
      ...cotizacion.aJson(),
      if (!cotizacion.modifica) 'precios_al': ?cotizacion.preciosAl,
    },
    cotizacion.empresa,
    cotizacion.obra,
    cotizacion.totales.total,
  );
  try {
    final clave = cotizacion.clave;
    final (folio, version) = switch (cotizacion) {
      Cotizacion(:final marca?, :final folio?) => (
        folio,
        await guardarVersion(folio, clave, marca, datos),
      ),
      _ => (await guardar(clave, datos), 1),
    };
    return Generada(
      folio: folio,
      empresa: empresa,
      obra: obra,
      total: total,
      version: version,
      copia: copia,
    );
  } on NoGuardado catch (error) {
    if (error.yaExiste) cotizacion.otraClave();
    if (!error.sinRed || copia == null || !esCelular || cotizacion.modifica) {
      rethrow;
    }
  }
  try {
    await copia.encolar(
      Envio(
        clave: cotizacion.clave,
        funcion: 'guardar_cotizacion',
        datos: {
          ...datos,
          'folio': cotizacion.folio,
          'fecha': DateTime.now().toUtc().toIso8601String(),
          'total': total,
        },
      ),
    );
  } catch (error, pila) {
    debugPrint('Guardar sin señal: $error\n$pila');
    throw const NoGuardado('No se pudo guardar en el celular.');
  }
  return PorEnviarse(copia, folio: cotizacion.folio, total: total);
}

void _otraCotizacion(BuildContext context, Copia? copia) =>
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => Cotizar.nueva(copia)),
    );

/// Hecha sin señal: quedó en el celular.
class PorEnviarse extends StatelessWidget {
  const PorEnviarse(this.copia, {super.key, this.folio, required this.total});

  final Copia copia;

  /// Nulo si se asigna al volver la señal.
  final String? folio;
  final double total;

  @override
  Widget build(BuildContext context) => ListoParaEnviar(
    modulo: 'Cotización',
    titulo: folio == null ? 'Cotización guardada' : '$folio guardado',
    datos: [
      Text(
        folio == null
            ? 'Al volver la señal se envía sola y recibe su folio y su PDF'
            : 'Al volver la señal se envía solo y se crea su PDF',
        textAlign: TextAlign.center,
        style: const TextStyle(color: textoSuave),
      ),
      Text(pesos(total), style: estiloTotal(context)),
    ],
    seguir: 'Otra cotización',
    alSeguir: () => _otraCotizacion(context, copia),
  );
}

/// El PDF de esa [version]. El servidor lo crea la primera vez y lo guarda.
Future<Uint8List> pdfDeCotizacion(String folio, int version) =>
    archivosRecientes.leerOTraer((
      folio,
      version,
    ), () => _pedirPdf(folio, version));

Future<Uint8List> _pedirPdf(String folio, int version) async {
  final respuesta = await Supabase.instance.client.functions
      .invoke(
        'cotizacion-pdf',
        body: {'folio': folio, 'version': version},
        region: 'us-east-1', // Junto a la base; sin esto corre en otra región.
      )
      .timeout(const Duration(seconds: 20));
  return respuesta.data as Uint8List;
}

/// El folio recién creado o modificado, con su PDF listo para compartir.
class Generada extends StatelessWidget {
  const Generada({
    super.key,
    required this.folio,
    required this.empresa,
    required this.obra,
    required this.total,
    this.version = 1,
    this.copia,
  });

  final String folio;
  final String empresa;
  final String obra;
  final double total;
  final int version;
  final Copia? copia;

  @override
  Widget build(BuildContext context) => ListoParaEnviar(
    modulo: 'Cotización',
    titulo: version > 1 ? '$folio actualizado' : '$folio lista',
    datos: [
      Text(
        empresa,
        textAlign: TextAlign.center,
        style: const TextStyle(color: textoSuave),
      ),
      Text(pesos(total), style: estiloTotal(context)),
    ],
    archivo: ArchivoPdf(
      nombre: nombreDeCotizacion(folio, empresa, obra),
      titulo: '$folio Cotización.pdf',
      detalle: 'Versión $version',
      pedir: () => pdfDeCotizacion(folio, version),
    ),
    seguir: version > 1 ? 'Ver folio' : 'Otra cotización',
    // El folio sigue abierto debajo.
    alSeguir: version > 1
        ? () => Navigator.pop(context)
        : () => _otraCotizacion(context, copia),
  );
}
