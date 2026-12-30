import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  runApp(const SicamApp());
}

/// Falla si la base no contesta.
Future<void> conectar() async {
  const url = String.fromEnvironment('API_URL');
  if (url.isEmpty) throw StateError('Falta API_URL al compilar');
  await Supabase.initialize(
    url: url,
    publishableKey: const String.fromEnvironment('PUBLISHABLE_KEY'),
  );
  try {
    await Supabase.instance.client.from('folios').select('id').limit(1);
  } on PostgrestException catch (error) {
    // Sin iniciar sesión, la base contesta que no hay permiso: sí hay conexión.
    // ponytail: el inicio de sesión (#6) reemplaza esta consulta.
    if (error.code != '42501') rethrow;
  }
}

class SicamApp extends StatefulWidget {
  const SicamApp({super.key});

  @override
  State<SicamApp> createState() => _SicamAppState();
}

class _SicamAppState extends State<SicamApp> {
  final _conexion = conectar()
      .timeout(const Duration(seconds: 10))
      .onError<Object>((error, pila) {
        debugPrint('Sin conexión: $error\n$pila');
        throw error;
      });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SICAM',
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('SICAM'),
              FutureBuilder(
                future: _conexion,
                builder: (context, conexion) => Text(
                  conexion.hasError
                      ? 'Sin conexión'
                      : conexion.connectionState == ConnectionState.done
                      ? 'Conectado'
                      : 'Conectando…',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
