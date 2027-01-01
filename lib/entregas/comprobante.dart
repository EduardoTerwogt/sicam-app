import 'dart:math';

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
      nombre: nombreDeComprobante(
        folio.folio,
        folio.entregas.length + 1,
        completa: entrega.completa(folio),
      ),
      titulo: '${folio.folio} Comprobante ${folio.entregas.length + 1}.pdf',
      detalle: 'Sin precios',
      pedir: () async =>
          entrega.comprobante ?? await crearComprobante(folio, entrega),
    ),
    seguir: 'Más entregas',
    alSeguir: () => Navigator.popUntil(
      context,
      (ruta) => !const [rutaFinal, rutaDeEntrega].contains(ruta.settings),
    ),
  );
}

/// El PDF de una entrega, sin precios. No necesita señal.
Future<Uint8List> crearComprobante(Folio folio, Entrega entrega) async =>
    // Aparte, para no detener la pantalla mientras se dibuja.
    compute(_dibujar, (
      folio: folio,
      entrega: entrega,
      firma: await entrega.imagenDeFirma(),
      logo: await rootBundle.load('assets/logo_pdf.png'),
      normal: await rootBundle.load('assets/Inter-Regular.ttf'),
      negrita: await rootBundle.load('assets/Inter-SemiBold.ttf'),
    ));

typedef _Partes = ({
  Folio folio,
  Entrega entrega,
  Uint8List firma,
  ByteData logo,
  ByteData normal,
  ByteData negrita,
});

/// Dónde va cada foto, completa, en una hoja de [ancho]: orillas alineadas y sin pasar de [alto].
/// [proporciones] es lo ancho entre lo alto de cada una, de dos a cinco fotos.
List<Rect> acomodarFotos(List<double> proporciones, double ancho, double alto) {
  const hueco = 7.5;
  final r = proporciones;
  double suma(Iterable<int> fila) => fila.fold(0, (s, i) => s + r[i]);
  final lugares = List.filled(r.length, Rect.zero);
  // Una fila de la misma altura, centrada.
  double ponerFila(List<int> fila, double arriba, double altura) {
    var x = (ancho - suma(fila) * altura - hueco * (fila.length - 1)) / 2;
    for (final i in fila) {
      lugares[i] = Rect.fromLTWH(x, arriba, r[i] * altura, altura);
      x += r[i] * altura + hueco;
    }
    return arriba + altura + hueco;
  }

  double altoDeFila(List<int> fila, double ancho) =>
      (ancho - hueco * (fila.length - 1)) / suma(fila);
  final todas = [for (var i = 0; i < r.length; i++) i];

  if (r.length > 3) {
    // Dos arriba y las demás abajo: el reparto con las alturas más parecidas.
    late List<int> arriba, abajo;
    var diferencia = double.infinity;
    for (final i in todas) {
      for (final j in todas.skip(i + 1)) {
        final resto = [...todas]
          ..remove(i)
          ..remove(j);
        final d = (altoDeFila([i, j], ancho) - altoDeFila(resto, ancho)).abs();
        if (d < diferencia) (diferencia, arriba, abajo) = (d, [i, j], resto);
      }
    }
    // Las dos filas miden lo mismo de ancho; si son muy altas, menos que la hoja.
    final (a, b) = (1 / suma(arriba), 1 / suma(abajo));
    final huecos = hueco * (a + (abajo.length - 1) * b - 1);
    final comun = min(ancho, (alto + huecos) / (a + b));
    final y = ponerFila(arriba, 0, altoDeFila(arriba, comun));
    ponerFila(abajo, y, altoDeFila(abajo, comun));
  } else if (r.length == 3 && r.where((p) => p > 1).length >= 2) {
    // Una grande a la izquierda, la vertical si hay, y dos apiladas.
    final grande = max(0, r.indexWhere((p) => p <= 1));
    final [b, c] = [...todas]..remove(grande);
    final k = 1 / (1 / r[b] + 1 / r[c]); // Ancho de las apiladas por alto.
    final altura = min(alto, (ancho - hueco + k * hueco) / (r[grande] + k));
    final w = k * (altura - hueco);
    final x = (ancho - r[grande] * altura - hueco - w) / 2;
    lugares[grande] = Rect.fromLTWH(x, 0, r[grande] * altura, altura);
    final x2 = lugares[grande].right + hueco;
    lugares[b] = Rect.fromLTWH(x2, 0, w, w / r[b]);
    lugares[c] = Rect.fromLTWH(x2, w / r[b] + hueco, w, w / r[c]);
  } else {
    ponerFila(todas, 0, min(alto, altoDeFila(todas, ancho)));
  }
  return lugares;
}

Future<Uint8List> _dibujar(_Partes partes) {
  final (:folio, :entrega, :firma, :logo, :normal, :negrita) = partes;
  final imagenes = (
    logo: pw.MemoryImage(Uint8List.sublistView(logo)),
    firma: pw.MemoryImage(firma),
    fotos: [for (final foto in entrega.fotos.nonNulls) pw.MemoryImage(foto)],
  );
  final productos = [
    for (final p in folio.partidas)
      if (entrega.piezas.containsKey(p.id))
        (p.descripcion, escribirNumero(entrega.piezas[p.id])),
  ];
  // Muchos productos: compactos y en dos columnas.
  final muchos = productos.length > 12;

  // Medidas de la maqueta aprobada, en puntos.
  const ancho = 540.0;
  const marca = PdfColor.fromInt(0xFF054755);
  const tinta = PdfColor.fromInt(0xFF14212B);
  const gris = PdfColor.fromInt(0xFF566372);
  const linea = PdfColor.fromInt(0xFFD9E0E6);
  const alterno = PdfColor.fromInt(0xFFEDF6F9);
  final comun = pw.TextStyle(
    fontSize: 9.75,
    color: tinta,
    fontWeight: pw.FontWeight.normal,
  );
  final fuerte = comun.copyWith(fontWeight: pw.FontWeight.bold);
  final tenue = comun.copyWith(fontSize: 9, color: gris);
  final titulo = fuerte.copyWith(color: marca);

  // Igual que en el PDF de la cotización: Inter no tiene ⌀.
  String conLetra(String texto) => texto.trim().replaceAll(RegExp('[∅⌀]'), 'Ø');
  // Con tope: lo que no cabe en una hoja y no se puede partir detendría el PDF.
  pw.Widget escrito(String texto, pw.TextStyle estilo, {pw.TextAlign? lado}) =>
      pw.Text(conLetra(texto), style: estilo, maxLines: 40, textAlign: lado);
  pw.Widget dato(String nombre, String valor, {bool derecha = false}) =>
      pw.Column(
        crossAxisAlignment: derecha
            ? pw.CrossAxisAlignment.end
            : pw.CrossAxisAlignment.start,
        children: [
          pw.Text(nombre, style: tenue),
          pw.SizedBox(height: 1),
          escrito(valor.trim().isEmpty ? '—' : valor, fuerte),
        ],
      );

  pw.Widget enLinea(String nombre, String valor) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 1),
    child: pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Text(nombre, style: tenue),
        pw.SizedBox(width: 6),
        pw.Text(valor, style: fuerte),
      ],
    ),
  );

  final cuando = entrega.fecha!.toLocal();
  final fecha =
      '${dosCifras(cuando.day)}/${dosCifras(cuando.month)}/${cuando.year}, '
      '${cuando.hour}:${dosCifras(cuando.minute)}:${dosCifras(cuando.second)}';

  // [junto]: muchos productos con sus fotos en una sola hoja, con menos aire.
  pw.Widget encabezado(pw.Context hoja, bool junto) => pw.Container(
    margin: pw.EdgeInsets.only(bottom: junto ? 9 : 18),
    padding: pw.EdgeInsets.only(bottom: junto ? 9 : 13.5),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: marca, width: 2.25)),
    ),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Image(imagenes.logo, width: junto ? 127.5 : 147),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(
              'COMPROBANTE DE ENTREGA',
              style: titulo.copyWith(fontSize: 17.5),
            ),
            pw.SizedBox(height: 1.5),
            enLinea('Folio', folio.folio),
            if (hoja.pagesCount > 1)
              enLinea('Hoja', '${hoja.pageNumber} de ${hoja.pagesCount}'),
          ],
        ),
      ],
    ),
  );

  final pie = pw.Container(
    margin: const pw.EdgeInsets.only(top: 9),
    padding: const pw.EdgeInsets.only(top: 7.5),
    decoration: const pw.BoxDecoration(
      border: pw.Border(top: pw.BorderSide(color: linea, width: 0.75)),
    ),
    child: pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        for (final texto in const [
          'Margíl No.27, Col. Centro (Área 2) Delg. Cuauhtemoc, C.P. 06010',
          'sicam.ventas@gmail.com',
          '26-4659-83/55-1459-8720',
        ])
          pw.Text(texto, style: tenue),
      ],
    ),
  );

  pw.Widget celda(
    String texto,
    pw.TextStyle estilo,
    double alto, {
    bool centro = false,
  }) => pw.Container(
    constraints: pw.BoxConstraints(minHeight: alto),
    padding: pw.EdgeInsets.symmetric(horizontal: centro ? 2 : 6, vertical: 1.5),
    alignment: centro ? pw.Alignment.center : pw.Alignment.centerLeft,
    child: escrito(texto, estilo, lado: centro ? pw.TextAlign.center : null),
  );
  List<pw.Widget> celdasDe(int i, pw.TextStyle estilo, double alto) => [
    celda('${i + 1}', estilo.copyWith(color: gris), alto, centro: true),
    celda(productos[i].$1, estilo, alto),
    celda(productos[i].$2, estilo, alto, centro: true),
  ];
  List<pw.Widget> titulos(double alto) => [
    for (final (i, t) in const ['#', 'Descripción', 'Cantidad'].indexed)
      celda(
        t,
        tenue.copyWith(fontWeight: pw.FontWeight.bold),
        alto,
        centro: i != 1,
      ),
  ];
  const bajoTitulos = pw.BoxDecoration(
    border: pw.Border(bottom: pw.BorderSide(color: marca, width: 1.125)),
  );

  pw.Widget tablaAmplia() => pw.Table(
    columnWidths: const {
      0: pw.FlexColumnWidth(6),
      1: pw.FlexColumnWidth(80),
      2: pw.FlexColumnWidth(14),
    },
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      pw.TableRow(repeat: true, decoration: bajoTitulos, children: titulos(24)),
      for (var i = 0; i < productos.length; i++)
        pw.TableRow(
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(color: linea, width: 0.75)),
          ),
          children: celdasDe(i, comun.copyWith(fontSize: 10.5), 30),
        ),
    ],
  );

  // Se lee hacia abajo y luego a la derecha. Cada tramo llena más o menos una hoja, para no leer la
  // columna izquierda de todas las hojas antes que la derecha.
  List<pw.Widget> tablaEnColumnas(double alto) {
    final chica = comun.copyWith(fontSize: 8.625);
    final tramos = <pw.Widget>[];
    for (var desde = 0; desde < productos.length;) {
      final cuantos = min(desde == 0 ? 50 : 68, productos.length - desde);
      final mitad = (cuantos + 1) ~/ 2;
      if (desde > 0) tramos.add(pw.NewPage(freeSpace: 200));
      tramos.add(
        pw.Table(
          columnWidths: const {
            0: pw.FixedColumnWidth(23.5),
            1: pw.FlexColumnWidth(),
            2: pw.FixedColumnWidth(47),
            3: pw.FixedColumnWidth(15),
            4: pw.FixedColumnWidth(23.5),
            5: pw.FlexColumnWidth(),
            6: pw.FixedColumnWidth(47),
          },
          defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
          children: [
            pw.TableRow(
              repeat: true,
              children: [
                for (final (i, t) in [
                  ...titulos(19.5),
                  null,
                  ...titulos(19.5),
                ].indexed)
                  i == 3
                      ? pw.SizedBox()
                      : pw.Container(decoration: bajoTitulos, child: t),
              ],
            ),
            for (var n = 0; n < mitad; n++)
              pw.TableRow(
                children: [
                  for (final (lado, i) in [
                    desde + n,
                    desde + mitad + n,
                  ].indexed) ...[
                    if (lado == 1) pw.SizedBox(),
                    if (i < desde + cuantos)
                      for (final c in celdasDe(i, chica, alto))
                        pw.Container(color: n.isOdd ? alterno : null, child: c)
                    else
                      for (var v = 0; v < 3; v++) pw.SizedBox(),
                  ],
                ],
              ),
          ],
        ),
      );
      desde += cuantos;
    }
    return tramos;
  }

  final recibido = pw.Inseparable(
    child: pw.Center(
      child: pw.SizedBox(
        width: 195,
        child: pw.Column(
          children: [
            pw.Image(imagenes.firma, width: 120),
            pw.Container(
              margin: const pw.EdgeInsets.only(top: 2, bottom: 4.5),
              height: 0.75,
              color: tinta,
            ),
            pw.Text('Firma de recibido', style: fuerte),
            escrito(entrega.recibe, comun, lado: pw.TextAlign.center),
            pw.Text('Teléfono', style: fuerte),
            escrito(entrega.telefono, comun, lado: pw.TextAlign.center),
          ],
        ),
      ),
    ),
  );

  pw.Widget fotografias(double alto) {
    final lugares = acomodarFotos(
      [for (final foto in imagenes.fotos) foto.width! / foto.height!],
      ancho,
      alto,
    );
    return pw.Inseparable(
      child: pw.Column(
        children: [
          pw.Text('Fotografías', style: titulo),
          pw.SizedBox(height: 6),
          pw.SizedBox(
            width: ancho,
            height: lugares.map((l) => l.bottom).reduce(max),
            child: pw.Stack(
              children: [
                for (final (i, lugar) in lugares.indexed)
                  pw.Positioned(
                    left: lugar.left,
                    top: lugar.top,
                    child: pw.ClipRRect(
                      horizontalRadius: 4.5,
                      verticalRadius: 4.5,
                      child: pw.Image(
                        imagenes.fotos[i],
                        width: lugar.width,
                        height: lugar.height,
                        fit: pw.BoxFit.fill,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  pw.Document armar({required bool enUnaHoja}) {
    final junto = muchos && enUnaHoja;
    final hueco = pw.SizedBox(height: junto ? 9 : 18);
    return pw.Document(
      title: '${folio.folio} Comprobante',
      theme: pw.ThemeData.withFont(
        base: pw.Font.ttf(normal),
        bold: pw.Font.ttf(negrita),
      ),
    )..addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.letter,
        margin: pw.EdgeInsets.fromLTRB(36, junto ? 18 : 33, 36, 21),
        maxPages: 100,
        header: (hoja) => encabezado(hoja, junto),
        footer: (_) => pie,
        build: (_) => [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.SizedBox(width: 168, child: dato('Empresa', folio.empresa)),
              pw.SizedBox(width: 18),
              pw.Expanded(child: dato('Obra', folio.obra ?? '')),
              pw.SizedBox(width: 18),
              dato('Entregado', fecha, derecha: true),
            ],
          ),
          if (entrega.comentarios.trim().isNotEmpty) ...[
            pw.SizedBox(height: junto ? 6 : 10.5),
            pw.Text('Comentarios', style: tenue),
            pw.SizedBox(height: 1),
            // Uno largo puede pasar a la siguiente hoja.
            pw.Text(
              conLetra(entrega.comentarios),
              style: comun,
              overflow: pw.TextOverflow.span,
            ),
          ],
          hueco,
          if (muchos)
            ...tablaEnColumnas(junto ? 14.25 : 16.5)
          else
            tablaAmplia(),
          hueco,
          recibido,
          if (enUnaHoja) ...[
            hueco,
            fotografias(270),
          ] else ...[
            pw.NewPage(),
            fotografias(570),
          ],
        ],
      ),
    );
  }

  // Cuatro o cinco fotos van siempre en su hoja; dos o tres, solo si no cabe todo en una.
  if (imagenes.fotos.length < 4) {
    final doc = armar(enUnaHoja: true);
    if (doc.document.pdfPageList.pages.length == 1) return doc.save();
  }
  return armar(enUnaHoja: false).save();
}
