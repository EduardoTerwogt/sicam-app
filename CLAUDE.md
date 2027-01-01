# SICAM

App única de cotizaciones y entregas para Android, Windows y Mac. No hay versión de iPhone ni web.

## Dónde está cada cosa

- **Qué hace la app:** [PRD](https://app.notion.com/p/446439543d00816c8de4e2d44d58bb23)
- **Cómo se construye:** [TRD](https://app.notion.com/p/446439543d0081d898c2e35a28f10dca)
- **Cómo se ve:** [guía de pantallas](https://app.notion.com/p/446439543d0081c1b61dfb79d7583820)
- **Qué sigue y cómo va:** los tickets de este repositorio, por etapa, y el Project [SICAM](https://github.com/users/EduardoTerwogt/projects/3)

El avance vive solo en los tickets. No crear archivos de estado, plan ni roadmap.

## Orden

Réplica de lo que hoy funciona (etapas 1 a 3), revisión de la réplica (4), mejoras (5), funciones nuevas (6), migrar los datos (7) y lanzamiento en Android, Windows y Mac (8). El equipo sigue con las apps actuales hasta el lanzamiento.

Se para en el ticket #30: Lalo revisa la réplica completa y nada de la etapa 5 empieza sin su sí. Los tickets de la 5 son borradores en espera.

Cada etapa es un hito y cada título empieza con su lugar: `3.5` es el quinto ticket de la etapa 3. El número con `#` no indica orden. Un ticket nuevo lleva hito y lugar.

## Quién hace qué

- Lalo es Product Manager: decide, aprueba documentos y prueba versiones. Escríbele en español sencillo, sin tecnicismos.
- Claude hace el resto: redacta tickets, diseña, programa, revisa, publica y mantiene la documentación.

## Retomar el trabajo

1. Si hay un PR abierto, sigue ese ticket: lee su última nota.
2. Si no, toma el ticket abierto con el lugar más bajo cuyo "Depende de" esté cerrado y que no tenga la etiqueta `futuro`.
3. Los de `necesita a Lalo` requieren algo suyo: pídeselo y avanza con otro.

## Cada ticket

1. Lee el ticket y las historias que cita. Si algo contradice el PRD o el TRD, pregunta antes de programar.
2. Trabaja en una rama y abre un PR en borrador con `Closes #N`: eso mueve el ticket a "In progress".
3. Al programar usa `/ponytail` y `/caveman`, y `/simplify` antes de la revisión. Prueba primero lo que pide "Listo cuando" y deja la evidencia en el PR.
4. Pide una revisión a una sesión que no haya escrito el código (`/code-review`).
5. Claude lo integra, sin pedir permiso a Lalo, con la revisión automática en verde y los hallazgos resueltos. Al integrarse, el ticket se cierra solo.
6. Si paras a la mitad, sube la rama y deja en el ticket una nota: qué quedó, qué falta y qué sigue.

Lo que aparezca fuera del ticket se vuelve otro ticket.

## Correr y probar

Requiere la versión de Flutter fijada en `pubspec.yaml`, con Android Studio, Xcode o Visual Studio según el sistema.

- **Preparar:** `flutter pub get`
- **Abrir:** con la base encendida, `flutter run --dart-define-from-file=build/base.env -d macos`, `-d windows` o `-d <id>`; `flutter devices` lista los equipos y emuladores. En Android, antes `adb reverse tcp:54321 tcp:54321`.
- **Antes de subir:** `dart format .`, `flutter analyze` y `flutter test`.
- **Probar como una persona:** `./probar.sh` crea una base temporal, corre todo `integration_test/` en Linux y la borra. `./probar.sh macos` usa otro equipo y `./probar.sh linux <archivo>`, solo esas pruebas. Si algo falla, la captura queda en `build/capturas/`; en GitHub, al final de la corrida.

En GitHub nada corre en borradores ni si solo cambia documentación, salvo "Freno", que corre cuando cambian las migraciones. "Revisión" corre todas las pruebas en Linux. "Plataformas" las corre en Android, Mac y Windows y compila la de iPhone: a mano al cerrar cada etapa, o sola si cambian dependencias o carpetas de plataforma. "Publicar" convierte en versión de Mac cada cambio de la app que llega a `main`, con la base de pruebas: prueba que la versión anterior pase a la nueva y la publica en Releases, y las apps instaladas la reciben solas. Su secreto `PUBLICAR` trae la base y la clave que firma; la copia de esa clave está en el llavero de la Mac de Lalo, cuenta `sicam`. "App para ver" compila, a mano, la del simulador de iPhone; su clave publicable se escribe al lanzarla. El simulador solo sirve para que Lalo vea el diseño del celular.

El código va en `lib/`, por módulo: `cotizador`, `entregas` y `administracion`.

## Base de datos

Requiere Docker y Node. Todo vive en `supabase/`: `migrations/` es la estructura, igual en todos los ambientes, y `seed.sql`, los datos inventados, que solo se cargan en la base local.

- **Encender:** `npx supabase@2.122.1 start`, y para abrir la app, `mkdir -p build && npx supabase@2.122.1 status -o env > build/base.env`
- **PDF final firmado:** esta base no lo crea, porque desde Docker no alcanza su propia dirección. Se prueba con `./probar.sh`.
- **Crear desde cero:** `npx supabase@2.122.1 db reset`
- **Entrar:** con los usuarios inventados de `seed.sql`: `vendedor`, `operador` y `desactivado`.
- **Probar:** `npx supabase@2.122.1 test db`

## Mejoras y funciones nuevas

Lalo las describe. Después: historias de usuario, PRD, pantallas, TRD si cambia, y tickets al final. Cada paso empieza cuando él aprueba el anterior.

## Pruebas como una persona

- Todo ticket con pantalla agrega o actualiza una prueba en `integration_test/` que toca, escribe y navega como lo haría el vendedor o el operador. Sin ella no se integra.
- Se usa `integration_test` de Flutter en Android, Mac y Windows. Patrol se suma solo en Android, para cámara, permisos, compartir y notificaciones.
- Cada prueba usa `prueba()` y `esperar()` de `integration_test/apoyo.dart`, y la base temporal con datos inventados, nunca producción.
- Se suman a las pruebas de código, no las reemplazan.

### Cuándo corre cada prueba

- **Mientras se construye:** solo las del ticket y las de lo que toca.
- **Antes de integrar:** todas, una vez y en Linux, cuando el PR deja de ser borrador. Si solo cambia documentación, ninguna.
- **Al cerrar una etapa:** todas, en Android, Mac y Windows. Lo hace quien cierra el último ticket de la etapa.

### Cómo se mantienen al día

- El mismo PR que agrega o cambia una función agrega o corrige sus pruebas.
- Una prueba nueva cuenta solo si falla sin el cambio y pasa con él. El PR muestra ambas corridas.
- El nombre de cada prueba empieza con su historia del PRD, por ejemplo `COT-1`. Al cerrar una etapa se compara la lista: ninguna historia terminada queda sin prueba.

## Reglas sin excepción

- El operador nunca recibe precios de venta, utilidad ni avisos de precio, tampoco en datos ocultos.
- Las hojas, Apps Script, AppSheet y carpetas actuales de SICAM son de solo lectura.
- Nada de datos de clientes, precios reales, claves ni contraseñas en el repositorio, tickets o PR.
- Los datos nunca se borran; los archivos, solo cuando ya se comprobó su copia en Drive.
- Los errores se muestran, nunca se callan. Si algo no se guardó, la app lo dice.
- Un error se arregla desde su causa, no con un parche.
- Una prueba no se cambia solo para que pase; se cambia si cambió lo que la app debe hacer.
- Todo cambio a la base de datos es una migración numerada en `supabase/migrations/`. La que ya se aplicó no se edita: se agrega otra.
- Los dos frenos de borrado no se quitan ni se rodean:
  - **En GitHub:** "Freno" pone en rojo el PR cuyas migraciones borran datos. Claude le explica a Lalo qué se borraría y le da el enlace y el texto exacto que muestra la revisión; Lalo lo escribe él mismo como comentario en el PR. Después Claude repite la revisión. Claude nunca escribe ese comentario, tampoco desde el navegador o la terminal de Lalo.
  - **En la computadora:** `.claude/hooks/freno_borrado.py` pide confirmación antes de borrar. En los hilos en la nube no corre: ahí, todo borrado fuera de una migración necesita antes el sí de Lalo.
  - **Lo que no detectan:** cambios que sobrescriben datos en masa y SQL armado por partes. Claude pide el sí de Lalo por su cuenta. GitHub tampoco impide integrar en rojo: no se hace.
- Ningún documento pasa de 2 páginas; lo ideal es menos. Al cambiar algo, se corrige en todos lados y no quedan restos.
- Publicar en producción o pagar algo requiere el sí de Lalo.
- `ponytail` no recorta validaciones, seguridad ni pruebas. `caveman` acorta todo: chat, tickets, PR y documentos, sin perder criterios, negaciones ni detalles. A Lalo se le escribe breve, en frases completas.
