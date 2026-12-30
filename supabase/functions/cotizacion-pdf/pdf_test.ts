import { PDFDocument } from "pdf-lib";
import { atender } from "./atender.ts";
import { crearPdf } from "./pdf.ts";
import { LOGO } from "./recursos.ts";

const cotizacion = (partidas: number) => ({
  folio: "PRUEBA1",
  fecha: "30-dic-2026",
  empresa: "Empresa inventada",
  partidas: Array.from({ length: partidas }, (_, i) => ({
    descripcion: `Producto de prueba número ${i + 1}, de 1/2" y ñ`,
    cantidad: 2,
    unitario: 100,
    importe: 200,
  })),
  subtotal: partidas * 200,
  iva: null,
  total: partidas * 200,
});
const entrega = { fecha: "30/12/2026", recibe: "Persona", firma: LOGO };

const casos: [string, Parameters<typeof crearPdf>[0], number][] = [
  ["una hoja llena", cotizacion(34), 1],
  ["una partida más pasa a la segunda", cotizacion(35), 2],
  ["tres hojas", cotizacion(80), 3],
  ["firmada", { ...cotizacion(5), entrega }, 1],
  ["datos y comentario al máximo", {
    ...cotizacion(5),
    obra: "Obra ".repeat(100),
    contacto: "Contacto ".repeat(55),
    entrega: { ...entrega, comentario: "Comentario ".repeat(45) },
  }, 1],
  ["palabra más ancha que la celda", {
    ...cotizacion(0),
    partidas: [{ descripcion: "X".repeat(5000) }],
  }, 3],
];
for (const [nombre, datos, hojas] of casos) {
  Deno.test(nombre, async () => {
    const pdf = await PDFDocument.load(await crearPdf(datos));
    if (pdf.getPageCount() !== hojas) {
      throw new Error(`salieron ${pdf.getPageCount()} hojas, no ${hojas}`);
    }
  });
}

const buena = cotizacion(1);
const peticiones: [string, string, unknown, number][] = [
  ["personal", "authenticated", buena, 200],
  ["clave pública", "anon", buena, 403],
  ["sin total", "authenticated", { ...buena, total: undefined }, 400],
  ["total con letras", "authenticated", { ...buena, total: "abc" }, 400],
  ["sin partidas", "authenticated", { ...buena, partidas: [] }, 400],
];
for (const [nombre, role, cuerpo, estado] of peticiones) {
  Deno.test(`petición: ${nombre}`, async () => {
    const respuesta = await atender(
      new Request("http://localhost", {
        method: "POST",
        headers: {
          Authorization: `Bearer x.${btoa(JSON.stringify({ role }))}.x`,
        },
        body: JSON.stringify(cuerpo),
      }),
    );
    await respuesta.body?.cancel();
    if (respuesta.status !== estado) {
      throw new Error(`respondió ${respuesta.status}, no ${estado}`);
    }
  });
}
