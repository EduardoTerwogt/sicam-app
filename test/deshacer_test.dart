import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/cotizar.dart' show queCambio;
import 'package:sicam/cotizador/guardar.dart' show NoGuardado;
import 'package:sicam/deshacer.dart';

void main() {
  late Cambios cambios;
  late String valor;
  setUp(() {
    cambios = Cambios();
    valor = '';
  });

  void escribir(String nuevo, {Object dueno = 'pantalla', String? campo}) {
    cambios.anotarValor(
      dueno,
      valor,
      leer: () => valor,
      poner: (anterior) => valor = anterior,
      campo: campo,
    );
    valor = nuevo;
  }

  test(
    'COT-2: deshace y rehace en orden, y un cambio nuevo quita lo rehecho',
    () async {
      escribir('a');
      escribir('b');
      expect(await cambios.deshacer(), 'Cambio deshecho');
      expect(valor, 'a');
      await cambios.deshacer();
      expect(valor, '');
      expect(await cambios.deshacer(), 'Nada por deshacer');
      await cambios.deshacer(rehacer: true);
      expect(await cambios.deshacer(rehacer: true), 'Cambio rehecho');
      expect(valor, 'b');
      await cambios.deshacer();
      escribir('c');
      expect(await cambios.deshacer(rehacer: true), 'Nada por rehacer');
      await cambios.deshacer();
      expect(valor, 'a');
    },
  );

  test(
    'COT-2: lo que se escribe seguido en un campo se deshace junto',
    () async {
      escribir('1', campo: 'precio');
      escribir('12', campo: 'precio');
      escribir('otro', campo: 'nombre');
      await cambios.deshacer();
      expect(valor, '12');
      await cambios.deshacer();
      expect(valor, '');
    },
  );

  test(
    'CIE-3: al cerrar una pantalla se olvida lo suyo, no lo guardado',
    () async {
      cambios.anotar(
        Paso(nombre: 'Costo', () => throw const NoGuardado('Cambió después')),
      );
      escribir('a');
      cambios.olvidar('pantalla');
      // Si ya no se puede, lo dice y deja de estorbar.
      expect(await cambios.deshacer(), 'Cambió después');
      expect(await cambios.deshacer(), 'Nada por deshacer');
      expect(valor, 'a');
    },
  );

  test('COT-2: reconoce qué cambió en la cotización', () {
    Map<String, Object?> con(List<Object> partidas, {String clave = 'x'}) => {
      'clave': clave,
      'partidas': partidas,
    };
    const pala = {'nombre': 'PALA', 'unitario': 1};
    expect(queCambio(con([pala]), con([pala], clave: 'y')).hay, isFalse);
    final precio = queCambio(
      con([pala]),
      con([
        {...pala, 'unitario': 2},
      ]),
    );
    expect((precio.hay, precio.campo), (true, '/partidas/0/unitario'));
    final otra = queCambio(con([pala]), con([pala, pala]));
    expect((otra.hay, otra.campo), (true, null));
  });
}
