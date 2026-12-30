import 'package:material_ui/material_ui.dart';

import 'administracion/acceso.dart';
import 'cotizador/cotizar.dart';
import 'cotizador/generada.dart';
import 'entregas/pendientes.dart';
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: const Padding(
        padding: EdgeInsets.only(left: 16),
        child: Logo(32),
      ),
      title: Text(permiso == 'total' ? 'Inicio' : 'Entregas pendientes'),
      actions: [
        IconButton(
          tooltip: 'Salir',
          icon: const Icon(Icons.logout),
          onPressed: salir,
        ),
      ],
    ),
    body: permiso != 'total'
        ? const Pendientes()
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 60)),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const Cotizar(generar: generar),
                  ),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Nueva cotización'),
              ),
            ],
          ),
  );
}
