import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'administracion/acceso.dart';
import 'estilo.dart';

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
class Principal extends StatelessWidget {
  const Principal({super.key, required this.permiso});

  final String permiso;

  Future<void> _salir() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } on AuthRetryableFetchException {
      // Sin señal también sale: la sesión ya se quitó de este equipo.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Image.asset('assets/logo_sicam.png', semanticLabel: 'SICAM'),
      ),
      title: Text(permiso == 'total' ? 'Inicio' : 'Entregas pendientes'),
      actions: [
        IconButton(
          tooltip: 'Salir',
          icon: const Icon(Icons.logout),
          onPressed: _salir,
        ),
      ],
    ),
  );
}
