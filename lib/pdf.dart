import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'barra.dart';
import 'estilo.dart';

/// Un PDF para verlo, descargarlo y compartirlo. [pedir] lo trae, y se repite si falla.
/// [enLista], es un renglón entre otros y se pide hasta que se toca; con [enlace], solo ese texto.
class ArchivoPdf extends StatefulWidget {
  const ArchivoPdf({
    super.key,
    required this.nombre,
    required this.detalle,
    required this.pedir,
    this.enLista = false,
    this.titulo,
    this.enlace,
  });

  final String nombre;
  final String detalle;
  final Future<Uint8List> Function() pedir;
  final bool enLista;

  /// Lo que se lee, si no es el nombre del archivo.
  final String? titulo;
  final String? enlace;

  @override
  State<ArchivoPdf> createState() => _ArchivoPdfState();
}

class _ArchivoPdfState extends State<ArchivoPdf> {
  Uint8List? _pdf;
  bool _pidiendo = false;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    if (!widget.enLista) _pedir();
  }

  Future<void> _pedir() async {
    setState(() {
      _pidiendo = true;
      _fallo = false;
    });
    try {
      _pdf = await widget.pedir();
    } catch (error, pila) {
      debugPrint('PDF ${widget.nombre}: $error\n$pila');
      _fallo = true;
    }
    if (mounted) setState(() => _pidiendo = false);
  }

  /// Lo que hace un botón; nada mientras no haya PDF, salvo pedirlo en una lista.
  VoidCallback? _al(String accion, Future<void> Function() hacer) =>
      _pidiendo || (_pdf == null && !widget.enLista)
      ? null
      : () => _intentar(accion, hacer);

  Future<void> _intentar(String accion, Future<void> Function() hacer) async {
    if (_pdf == null) await _pedir();
    if (_pdf == null || !mounted) return;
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
        behavior: SnackBarBehavior.floating, // Lo pide el ancho.
        width: MediaQuery.sizeOf(context).width >= 600 ? 420 : null,
      ),
    );

  Future<void> _ver() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      // Sigue siendo parte de donde se abrió: así no aparece la barra al entregar.
      settings: ModalRoute.settingsOf(context),
      builder: (_) => Scaffold(
        appBar: AppBar(
          title: Text(widget.nombre),
          actions: [..._acciones(), const SizedBox(width: 4)],
        ),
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

  List<Widget> _acciones({bool compartir = true}) => [
    IconButton(
      tooltip: 'Descargar',
      icon: const Icon(Icons.download_outlined),
      onPressed: _al('Descargar', _descargar),
    ),
    if (compartir)
      Builder(
        builder: (boton) => IconButton(
          tooltip: 'Compartir',
          icon: const Icon(Icons.ios_share),
          onPressed: _al('Compartir', () => _compartir(boton)),
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final enLista = widget.enLista;
    if (widget.enlace case final enlace?) {
      return Semantics(
        button: true,
        child: Tooltip(
          message: widget.nombre,
          child: InkWell(
            onTap: _al('Abrir', _ver),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                _pidiendo
                    ? 'Abriendo…'
                    : _fallo
                    ? 'No se pudo. Reintentar'
                    : enlace,
                style: negrita.copyWith(color: _fallo ? rojo : acento),
              ),
            ),
          ),
        ),
      );
    }
    final enAndroid = defaultTargetPlatform == TargetPlatform.android;
    final renglon = ListTile(
      contentPadding: margenConBoton,
      leading: const Icon(Icons.description_outlined, color: acento),
      title: Text(widget.titulo ?? widget.nombre, style: negrita),
      subtitle: Text(
        _pidiendo
            ? (enLista ? 'Abriendo…' : 'Creando…')
            : _fallo
            ? 'No se pudo ${enLista ? 'abrir' : 'crear'} el PDF'
            : widget.detalle,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: _fallo ? rojo : null),
      ),
      onTap: _al('Abrir', _ver),
      trailing: _fallo
          ? TextButton(onPressed: _pedir, child: const Text('Reintentar'))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: _acciones(compartir: enAndroid || enLista),
            ),
    );
    if (enLista) return renglon;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Card(clipBehavior: Clip.antiAlias, child: renglon),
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

/// Marca las pantallas finales: ahí vuelve la barra de módulos del celular.
const rutaFinal = RouteSettings(name: 'final');

/// Lo que se acaba de guardar, con su PDF para enviarlo y un botón para seguir.
class ListoParaEnviar extends StatelessWidget {
  const ListoParaEnviar({
    super.key,
    required this.modulo,
    required this.titulo,
    this.datos = const [],
    required this.archivo,
    required this.seguir,
    required this.alSeguir,
  });

  /// El título de la barra.
  final String modulo;
  final String titulo;
  final List<Widget> datos;
  final ArchivoPdf archivo;
  final String seguir;
  final VoidCallback alSeguir;

  @override
  Widget build(BuildContext context) {
    // Con el menú de escritorio; sin él, a Inicio lleva la barra de abajo.
    final conMenu = ConUsuario.de(context) != null;
    return Scaffold(
      appBar: barra(context, modulo),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              spacing: 8,
              children: [
                const Icon(Icons.check_circle_outline, size: 64, color: listo),
                Text(titulo, style: Theme.of(context).textTheme.headlineSmall),
                ...datos,
                const SizedBox(height: 8),
                archivo,
                if (conMenu) ...[
                  SizedBox(
                    width: double.infinity,
                    child: TextButton(
                      onPressed: () =>
                          Navigator.popUntil(context, (ruta) => ruta.isFirst),
                      child: const Text('Volver a Inicio'),
                    ),
                  ),
                  TextButton(
                    style: botonSinFondo,
                    onPressed: alSeguir,
                    child: Text(seguir),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: conMenu
          ? null
          : SafeArea(
              minimum: const EdgeInsets.all(16),
              child: Center(
                heightFactor: 1,
                child: TextButton(onPressed: alSeguir, child: Text(seguir)),
              ),
            ),
    );
  }
}
