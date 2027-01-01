import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../cotizador/campos.dart';
import '../estilo.dart' show rojo, textoSuave;
import '../nombres_pdf.dart';
import '../pdf.dart';
import 'copia.dart';
import 'entrega.dart';

/// Marca las pantallas de un folio, que "Más entregas" cierra para volver a la lista.
const rutaDeEntrega = RouteSettings(name: 'entrega');

/// La entrega recién guardada, con su comprobante listo para compartir.
class EntregaGuardada extends StatelessWidget {
  EntregaGuardada(this.copia, this.folio, this.entrega, {super.key})
    : _sinComprobante = entrega.comprobante == null;

  final Copia copia;

  /// Como estaba antes de esta entrega.
  final Folio folio;
  final Entrega entrega;

  /// Se guardó sin él: aunque aquí se cree, no llega al servidor.
  final bool _sinComprobante;

  @override
  Widget build(BuildContext context) => ListoParaEnviar(
    modulo: 'Entrega',
    titulo: 'Entrega guardada',
    datos: [
      ListenableBuilder(
        listenable: copia,
        builder: (_, _) {
          final envio = copia.porEnviar
              .where((e) => e.clave == entrega.clave)
              .firstOrNull;
          return Semantics(
            liveRegion: true,
            child: Text(
              envio == null
                  ? 'Enviada'
                  : envio.error ??
                        (copia.enviando
                            ? 'Enviando…'
                            : 'Se envía sola al volver la señal'),
              textAlign: TextAlign.center,
              style: TextStyle(color: envio?.error == null ? textoSuave : rojo),
            ),
          );
        },
      ),
      if (_sinComprobante)
        const Text(
          'El comprobante no quedó en el folio. Compártelo desde aquí.',
          textAlign: TextAlign.center,
          style: TextStyle(color: rojo),
        ),
    ],
    archivo: ArchivoPdf(
      nombre: nombreDeComprobante(folio.folio, entrega.clave),
      titulo: '${folio.folio} Comprobante ${folio.entregas.length + 1}.pdf',
      detalle: 'Sin precios',
      pedir: () async =>
          entrega.comprobante ?? await crearComprobante(folio, entrega),
    ),
    seguir: 'Más entregas',
    alSeguir: () =>
        Navigator.popUntil(context, (ruta) => ruta.settings != rutaDeEntrega),
  );
}

/// El PDF de una entrega, con el diseño de hoy y sin precios. No necesita señal.
Future<Uint8List> crearComprobante(Folio folio, Entrega entrega) async =>
    // Aparte, para no detener la pantalla mientras se dibuja.
    compute(_dibujar, (
      folio: folio,
      entrega: entrega,
      firma: await entrega.imagenDeFirma(),
      logo: await rootBundle.load('assets/logo_pdf.png'),
      normal: await rootBundle.load('assets/Carlito-Regular.ttf'),
      negrita: await rootBundle.load('assets/Carlito-Bold.ttf'),
    ));

typedef _Partes = ({
  Folio folio,
  Entrega entrega,
  Uint8List firma,
  ByteData logo,
  ByteData normal,
  ByteData negrita,
});

Future<Uint8List> _dibujar(_Partes partes) {
  final folio = partes.folio;
  final entrega = partes.entrega;
  final doc = pw.Document(
    title: '${folio.folio} Comprobante',
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(partes.normal),
      bold: pw.Font.ttf(partes.negrita),
    ),
  );
  final logo = pw.MemoryImage(Uint8List.sublistView(partes.logo));
  final firma = pw.MemoryImage(partes.firma);

  const verde = PdfColor.fromInt(0xFF054855);
  const gris = PdfColor.fromInt(0xFF444444);
  final normal = pw.TextStyle(
    fontSize: 11,
    color: gris,
    fontWeight: pw.FontWeight.normal,
  );
  final negrita = normal.copyWith(fontWeight: pw.FontWeight.bold);
  final negra = negrita.copyWith(color: PdfColors.black);

  // Carlito no tiene estas medidas: se cambian igual que en el PDF de la cotización.
  String conLetra(String texto) =>
      texto.trim().replaceAll(RegExp('[∅⌀]'), 'Ø').replaceAll('′', "'");
  // Con tope: lo que no cabe en una hoja y no se puede partir detendría el PDF.
  pw.Widget escrito(String texto, pw.TextStyle estilo, {bool centro = false}) =>
      pw.Text(
        conLetra(texto),
        style: estilo,
        maxLines: 40,
        textAlign: centro ? pw.TextAlign.center : null,
      );
  pw.Widget dato(String nombre, String valor) => pw.RichText(
    // Un comentario largo puede pasar a la siguiente hoja.
    overflow: pw.TextOverflow.span,
    text: pw.TextSpan(
      text: '$nombre: ',
      style: negrita,
      children: [pw.TextSpan(text: conLetra(valor), style: normal)],
    ),
  );
  pw.Widget celda(String texto, pw.TextStyle estilo, {bool centro = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.all(3.5),
        child: escrito(texto, estilo, centro: centro),
      );
  // Alta como la de un celular en vertical: caben dos juntas y la opcional abajo.
  pw.Widget foto(Uint8List contenido) => pw.Container(
    width: 240,
    constraints: const pw.BoxConstraints(maxHeight: 427),
    child: pw.Image(pw.MemoryImage(contenido)),
  );

  final fecha = entrega.fecha!.toLocal();
  final enBlanco = negrita.copyWith(color: PdfColors.white);
  final enTabla = normal.copyWith(fontSize: 10, color: PdfColors.black);
  final [foto1!, foto2!, opcional] = entrega.fotos;

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(48.5, 50, 48.5, 36),
      maxPages: 100,
      build: (_) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Image(logo, width: 196),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(
                  'COMPROBANTE DE ENTREGA',
                  style: negra.copyWith(fontSize: 17),
                ),
                pw.SizedBox(height: 4),
                pw.Text('# de Venta', style: negrita),
                pw.Text(folio.folio, style: normal),
                pw.Text('Fecha de entrega', style: negrita),
                pw.Text(
                  '${dosCifras(fecha.day)}/${dosCifras(fecha.month)}/${fecha.year} '
                  '${fecha.hour}:${dosCifras(fecha.minute)}:${dosCifras(fecha.second)}',
                  style: normal,
                ),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        dato('Empresa', folio.empresa),
        dato('Obra', folio.obra ?? ''),
        pw.SizedBox(height: 11),
        dato('Comentarios', entrega.comentarios),
        pw.SizedBox(height: 11),
        pw.Text('Productos entregados', style: negra),
        pw.SizedBox(height: 3),
        pw.Table(
          border: pw.TableBorder.all(width: 0.75),
          columnWidths: const {
            0: pw.FlexColumnWidth(),
            1: pw.FixedColumnWidth(60),
          },
          children: [
            pw.TableRow(
              repeat: true,
              decoration: const pw.BoxDecoration(color: verde),
              children: [
                celda('Descripción', enBlanco),
                celda('Cantidad', enBlanco, centro: true),
              ],
            ),
            for (final p in folio.partidas)
              if (entrega.piezas.containsKey(p.id))
                pw.TableRow(
                  verticalAlignment: pw.TableCellVerticalAlignment.middle,
                  children: [
                    celda(p.descripcion, enTabla),
                    celda(
                      escribirNumero(entrega.piezas[p.id]),
                      enTabla,
                      centro: true,
                    ),
                  ],
                ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Inseparable(
          child: pw.Center(
            child: pw.Column(
              children: [
                pw.Image(firma, width: 120),
                pw.SizedBox(height: 6),
                pw.Text('Firma de recibido', style: negrita),
                escrito(entrega.recibe, normal, centro: true),
                pw.Text('Teléfono:', style: negrita),
                escrito(entrega.telefono, normal, centro: true),
              ],
            ),
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Inseparable(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Fotografías de entrega:', style: negra),
              pw.SizedBox(height: 8),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [foto(foto1), foto(foto2)],
              ),
            ],
          ),
        ),
        if (opcional != null) ...[
          pw.SizedBox(height: 10),
          pw.Center(child: foto(opcional)),
        ],
      ],
    ),
  );
  return doc.save();
}
