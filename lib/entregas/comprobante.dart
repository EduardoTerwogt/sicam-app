import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../cotizador/campos.dart';
import '../pdf.dart';
import 'copia.dart';
import 'entrega.dart';

/// Marca las pantallas de un folio, que "Más entregas" cierra para volver a la lista.
const rutaDeEntrega = RouteSettings(name: 'entrega');

/// La entrega recién guardada, con su comprobante listo para compartir.
class EntregaGuardada extends StatelessWidget {
  const EntregaGuardada(this.folio, this.entrega, {super.key});

  final Folio folio;
  final Entrega entrega;

  @override
  Widget build(BuildContext context) => ListoParaEnviar(
    barra: 'Entrega',
    titulo: 'Entrega guardada',
    archivo: ArchivoPdf(
      nombre: '${folio.folio} Comprobante ${_numero()}.pdf',
      detalle: 'Sin precios',
      pedir: () async =>
          entrega.comprobante ??= await crearComprobante(folio, entrega),
    ),
    seguir: 'Más entregas',
    alSeguir: () =>
        Navigator.popUntil(context, (ruta) => ruta.settings != rutaDeEntrega),
  );

  /// Su lugar entre las entregas del folio, que quizá ya la incluyen.
  int _numero() {
    final lugar = folio.entregas.toList().indexOf(entrega.clave);
    return lugar < 0 ? folio.entregas.length + 1 : lugar + 1;
  }
}

/// Cambia las medidas que Carlito no tiene, igual que el PDF de la cotización.
String _conLetra(String texto) =>
    texto.replaceAll(RegExp('[∅⌀]'), 'Ø').replaceAll('′', "'");

/// El PDF de una entrega, con el diseño de hoy y sin precios. No necesita señal.
Future<Uint8List> crearComprobante(Folio folio, Entrega entrega) async {
  Future<ByteData> letra(String cual) =>
      rootBundle.load('assets/Carlito-$cual.ttf');
  final doc = pw.Document(
    title: '${folio.folio} Comprobante',
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(await letra('Regular')),
      bold: pw.Font.ttf(await letra('Bold')),
    ),
  );
  final logo = pw.MemoryImage(
    Uint8List.sublistView(await rootBundle.load('assets/logo_pdf.png')),
  );
  final firma = pw.MemoryImage(await entrega.imagenDeFirma());

  const verde = PdfColor.fromInt(0xFF054855);
  const gris = PdfColor.fromInt(0xFF444444);
  final normal = pw.TextStyle(
    fontSize: 11,
    color: gris,
    fontWeight: pw.FontWeight.normal,
  );
  final negrita = normal.copyWith(fontWeight: pw.FontWeight.bold);
  final negra = negrita.copyWith(color: PdfColors.black);

  pw.Widget dato(String nombre, String valor) => pw.RichText(
    // Un comentario largo puede pasar a la siguiente hoja.
    overflow: pw.TextOverflow.span,
    text: pw.TextSpan(
      text: '$nombre: ',
      style: negrita,
      children: [pw.TextSpan(text: _conLetra(valor), style: normal)],
    ),
  );
  pw.Widget celda(
    String texto, {
    pw.TextStyle? estilo,
    bool centro = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.all(3.5),
    child: pw.Text(
      texto,
      style: estilo ?? const pw.TextStyle(fontSize: 10, color: PdfColors.black),
      textAlign: centro ? pw.TextAlign.center : null,
    ),
  );
  // Alta como la de un celular en vertical: caben dos juntas y la opcional abajo.
  pw.Widget foto(Uint8List contenido) => pw.Container(
    width: 240,
    constraints: const pw.BoxConstraints(maxHeight: 427),
    child: pw.Image(pw.MemoryImage(contenido)),
  );

  String dos(int n) => '$n'.padLeft(2, '0');
  final fecha = entrega.fecha!.toLocal();
  final enBlanco = negrita.copyWith(color: PdfColors.white);
  final fotos = [...entrega.fotos.nonNulls.map(foto)];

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
                  '${dos(fecha.day)}/${dos(fecha.month)}/${fecha.year} '
                  '${fecha.hour}:${dos(fecha.minute)}:${dos(fecha.second)}',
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
        dato('Comentarios', entrega.comentarios.trim()),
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
                celda('Descripción', estilo: enBlanco),
                celda('Cantidad', estilo: enBlanco, centro: true),
              ],
            ),
            for (final p in folio.partidas)
              if (entrega.piezas.containsKey(p.id))
                pw.TableRow(
                  verticalAlignment: pw.TableCellVerticalAlignment.middle,
                  children: [
                    celda(p.descripcion),
                    celda(escribirNumero(entrega.piezas[p.id]), centro: true),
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
                pw.Text(entrega.recibe.trim(), style: normal),
                pw.Text('Teléfono:', style: negrita),
                pw.Text(entrega.telefono.trim(), style: normal),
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
                children: [...fotos.take(2)],
              ),
            ],
          ),
        ),
        for (final opcional in fotos.skip(2)) ...[
          pw.SizedBox(height: 10),
          pw.Center(child: opcional),
        ],
      ],
    ),
  );
  return doc.save();
}
