import 'package:material_ui/material_ui.dart';

void main() {
  runApp(const SicamApp());
}

class SicamApp extends StatelessWidget {
  const SicamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'SICAM',
      home: Scaffold(body: Center(child: Text('SICAM'))),
    );
  }
}
