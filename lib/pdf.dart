import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'estilo.dart';

/// Un PDF para verlo, descargarlo y compartirlo. [pedir] lo trae, y se repite si falla.
class ArchivoPdf extends StatefulWidget {
  const ArchivoPdf({
    super.key,
    required this.nombre,
    required this.detalle,
    required this.pedir,
  });

  final String nombre;
  final String detalle;
  final Future<Uint8List> Function() pedir;

  @override
  State<ArchivoPdf> createState() => _ArchivoPdfState();
}

class _ArchivoPdfState extends State<ArchivoPdf> {
  Uint8List? _pdf;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    _pedir();
  }

  Future<void> _pedir() async {
    try {
      final pdf = await widget.pedir();
      if (mounted) setState(() => _pdf = pdf);
    } catch (error, pila) {
      debugPrint('PDF ${widget.nombre}: $error\n$pila');
      if (mounted) setState(() => _fallo = true);
    }
  }

  void _reintentar() {
    setState(() => _fallo = false);
    _pedir();
  }

  /// Lo que hace un botón; nada mientras no haya PDF.
  VoidCallback? _al(String accion, Future<void> Function() hacer) =>
      _pdf == null ? null : () => _intentar(accion, hacer);

  Future<void> _intentar(String accion, Future<void> Function() hacer) async {
    try {
      await hacer();
    } catch (error, pila) {
      debugPrint('$accion ${widget.nombre}: $error\n$pila');
      if (mounted) _avisar('No se pudo ${accion.toLowerCase()} el PDF');
    }
  }

  void _avisar(String texto) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(texto),
        behavior: SnackBarBehavior.floating,
        width: MediaQuery.sizeOf(context).width >= 600 ? 420 : null,
      ),
    );

  void _ver() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(widget.nombre)),
        body: PdfPreview(
          build: (_) => _pdf!,
          useActions: false,
          maxPageWidth: 800,
          scrollViewDecoration: const BoxDecoration(color: fondo),
          onError: (_, _) =>
              const Center(child: Text('No se pudo mostrar el PDF')),
        ),
      ),
    ),
  );

  Future<void> _descargar() async {
    final guardado = await FilePicker.saveFile(
      fileName: widget.nombre,
      bytes: _pdf!,
      mimeType: 'application/pdf',
    );
    if (guardado != null && mounted) _avisar('PDF descargado');
  }

  /// Abre el menú de compartir del equipo, junto al botón que lo pidió.
  Future<void> _compartir(BuildContext boton) {
    final caja = boton.findRenderObject()! as RenderBox;
    return SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(_pdf!, mimeType: 'application/pdf')],
        fileNameOverrides: [widget.nombre],
        subject: widget.nombre.replaceFirst('.pdf', ''),
        sharePositionOrigin: caja.localToGlobal(Offset.zero) & caja.size,
      ),
    );
  }

  /// Solo Android deja abrir WhatsApp con un archivo: ver MainActivity.kt.
  Future<void> _whatsApp() async {
    final abierto = await const MethodChannel('sicam/whatsapp')
        .invokeMethod<bool>('enviar', {'nombre': widget.nombre, 'pdf': _pdf});
    if (abierto != true && mounted) {
      _avisar('WhatsApp no está instalado');
    }
  }

  @override
  Widget build(BuildContext context) {
    final listo = _pdf != null;
    final enAndroid = defaultTargetPlatform == TargetPlatform.android;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.only(left: 16, right: 4),
            leading: const Icon(Icons.description_outlined, color: verde),
            title: Text(widget.nombre),
            subtitle: Text(
              listo
                  ? widget.detalle
                  : _fallo
                  ? 'No se pudo crear el PDF'
                  : 'Creando…',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: _fallo ? rojo : null),
            ),
            onTap: listo ? _ver : null,
            trailing: _fallo
                ? TextButton(
                    onPressed: _reintentar,
                    child: const Text('Reintentar'),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Descargar',
                        icon: const Icon(Icons.download_outlined),
                        onPressed: _al('Descargar', _descargar),
                      ),
                      if (enAndroid)
                        Builder(
                          builder: (boton) => IconButton(
                            tooltip: 'Compartir',
                            icon: const Icon(Icons.ios_share),
                            onPressed: _al(
                              'Compartir',
                              () => _compartir(boton),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        Builder(
          builder: (boton) => FilledButton.icon(
            onPressed: _al(
              'Compartir',
              enAndroid ? _whatsApp : () => _compartir(boton),
            ),
            icon: const Icon(Icons.ios_share, size: 20),
            label: Text(enAndroid ? 'Enviar por WhatsApp' : 'Compartir'),
          ),
        ),
      ],
    );
  }
}
