# SICAM

App única de cotizaciones y entregas para Android, Mac y Windows; iPhone es el segundo paso.

## Dónde está cada cosa

- **Qué hace la app:** [PRD](https://app.notion.com/p/446439543d00816c8de4e2d44d58bb23)
- **Cómo se construye:** [TRD](https://app.notion.com/p/446439543d0081d898c2e35a28f10dca)
- **Cómo se ve:** [guía de pantallas](https://app.notion.com/p/446439543d0081c1b61dfb79d7583820)
- **Qué sigue y cómo va:** los tickets de este repositorio, por hito, y el Project [SICAM](https://github.com/users/EduardoTerwogt/projects/3)

El avance vive solo en los tickets. No crear archivos de estado, plan ni roadmap.

## Quién hace qué

- Lalo es Product Manager: decide, aprueba documentos y prueba versiones. Escríbele en español sencillo, sin tecnicismos.
- Claude hace el resto: redacta tickets, diseña, programa, revisa, publica y mantiene la documentación.

## Retomar el trabajo

1. Si hay un PR abierto, sigue ese ticket: lee su última nota.
2. Si no, toma el ticket abierto de menor número cuyo "Depende de" esté cerrado y que no tenga la etiqueta `futuro`.
3. Los de `necesita a Lalo` requieren algo suyo: pídeselo y avanza con otro.

## Cada ticket

1. Lee el ticket y las historias que cita. Si algo contradice el PRD o el TRD, pregunta antes de programar.
2. Trabaja en una rama y abre un PR en borrador con `Closes #N`: eso mueve el ticket a "In progress".
3. Programa con la habilidad `ponytail`: lo más simple que funcione, sin recortar validaciones, seguridad ni pruebas. Prueba lo que pide "Listo cuando" y deja la evidencia en el PR.
4. Pasa `/simplify` y pide una revisión a una sesión que no haya escrito el código (`/code-review`).
5. Con la revisión automática en verde, los hallazgos resueltos y la evidencia completa, integra tú el PR. Lalo dio permiso permanente: no se lo pidas. Al integrarse, el ticket se cierra solo.
6. Si paras a la mitad, sube la rama y deja en el ticket una nota: qué quedó, qué falta y qué sigue.

Responde en el chat con la habilidad `caveman`: breve y sin relleno. Documentos, tickets, PR y mensajes a Lalo van en frases completas. Si una habilidad no está en tu cuenta, sigue lo que dice aquí.

Lo que aparezca fuera del ticket se vuelve otro ticket.

## Features nuevos

Entrevista a Lalo, PRD, TRD y tickets, en ese orden. Cada etapa empieza cuando él aprueba la anterior.

## Reglas sin excepción

- El operador nunca recibe precios de venta, utilidad ni avisos de precio, tampoco en datos ocultos.
- Las hojas, Apps Script, AppSheet y carpetas actuales de SICAM son de solo lectura.
- Nada de datos de clientes, precios reales, claves ni contraseñas en el repositorio, tickets o PR.
- Los datos nunca se borran; los archivos, solo cuando ya se comprobó su copia en Drive.
- Ningún documento pasa de 2 páginas; lo ideal es menos. Al cambiar algo, se corrige en todos lados y no quedan restos.
- Publicar en producción o pagar algo requiere el sí de Lalo. Al terminar el ticket #30 se le muestra la app completa antes de seguir.
