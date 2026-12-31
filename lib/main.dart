import 'package:material_ui/material_ui.dart';

import 'administracion/acceso.dart';
import 'entregas/copia.dart';
import 'entregas/pendientes.dart';
import 'entregas/por_enviar.dart';
import 'estilo.dart';
import 'inicio.dart';

void main() {
  runApp(const SicamApp());
}

class SicamApp extends StatelessWidget {
  const SicamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SICAM',
      theme: estilo,
      debugShowCheckedModeBanner: false,
      home: Acceso(abrir: (permiso) => Principal(permiso: permiso)),
    );
  }
}

/// Lo primero que ve cada quien. Los módulos se suman con sus tickets.
class Principal extends StatefulWidget {
  const Principal({super.key, required this.permiso});

  final String permiso;

  @override
  State<Principal> createState() => _PrincipalState();
}

class _PrincipalState extends State<Principal> {
  /// Una para todas las pantallas, mientras alguien esté dentro.
  final _copia = Copia(usuario: quienEntro());

  @override
  void dispose() {
    _copia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const Padding(
        padding: EdgeInsets.only(left: 16),
        child: Logo(32),
      ),
      title: Text(widget.permiso == 'total' ? 'Inicio' : 'Entregas pendientes'),
      actions: [
        PorEnviar(_copia),
        IconButton(
          tooltip: 'Salir',
          icon: const Icon(Icons.logout),
          onPressed: () async {
            if (await puedeSalir(context, _copia)) await salir();
          },
        ),
      ],
    ),
    body: widget.permiso == 'total' ? Inicio(_copia) : Pendientes(_copia),
  );
}
