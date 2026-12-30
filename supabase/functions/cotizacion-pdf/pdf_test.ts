import { PDFDocument } from "pdf-lib";
import { crearPdf } from "./pdf.ts";
import { LOGO } from "./recursos.ts";

const cotizacion = (partidas: number) => ({
  folio: "PRUEBA1",
  fecha: "30-dic-2026",
  empresa: "Empresa inventada",
  obra: "Obra con un nombre muy largo ".repeat(6),
  partidas: Array.from({ length: partidas }, (_, i) => ({
    descripcion: `Producto de prueba número ${i + 1}, de 1/2" y ñ`,
    cantidad: 2,
    unitario: 100,
    importe: 200,
  })),
  subtotal: partidas * 200,
  total: partidas * 200,
});
const entrega = {
  fecha: "30/12/2026",
  recibe: "Persona inventada",
  firma: LOGO,
};

const casos: [string, Parameters<typeof crearPdf>[0], number][] = [
  ["una hoja llena", cotizacion(34), 1],
  ["una partida más pasa a la segunda", cotizacion(35), 2],
  ["tres hojas", cotizacion(80), 3],
  ["firmada", { ...cotizacion(5), entrega }, 1],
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
