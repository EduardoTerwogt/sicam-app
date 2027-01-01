/// Cómo se llama cada PDF al descargarlo o compartirlo: los de cotización, igual que hoy.
library;

/// Sin los signos que un archivo no admite y sin pasar de 180 letras.
String _archivo(String nombre) {
  final limpio = nombre
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '${limpio.length > 180 ? limpio.substring(0, 180).trim() : limpio}.pdf';
}

/// [anterior], el número de una versión que ya no está en uso.
String nombreDeCotizacion(
  String folio,
  String empresa,
  String? obra, {
  int? anterior,
}) {
  final datos = [
    folio,
    empresa.trim(),
    obra?.trim() ?? '',
  ].where((d) => d.isNotEmpty).join(', ');
  return _archivo(
    '$datos - cotización${anterior == null ? '' : ' versión $anterior'}',
  );
}

const _meses = [
  'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', //
  'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre',
];

/// [fecha], la de la cotización como la manda la base: "05-dic-2026".
String nombreDeFinal(String folio, String empresa, String fecha) {
  final [dia, mes, _] = fecha.split('-');
  final nombre = _meses.firstWhere((m) => m.toLowerCase().startsWith(mes));
  return _archivo(
    '$folio - ${empresa.trim()} - ${int.parse(dia)}, $nombre - (FINAL FIRMADO)',
  );
}

/// [numero], el lugar de la entrega en su folio, o cero si no se sabe cuál es; [completa], si con ella ya no faltó nada.
String nombreDeComprobante(String folio, int numero, {required bool completa}) {
  final cual = switch (numero) {
    0 => '',
    1 when completa => '_Entrega completa',
    _ when completa => '_Entrega final',
    _ => '_Entrega $numero',
  };
  return _archivo('Comprobante_$folio$cual');
}
