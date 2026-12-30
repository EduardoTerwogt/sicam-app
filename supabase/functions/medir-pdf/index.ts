import { crearPdf } from "../cotizacion-pdf/pdf.ts";
import { LOGO } from "../cotizacion-pdf/recursos.ts";

// Temporal (#3): crea PDF con datos inventados para medir el límite de proceso.
// Abierta porque no recibe datos ni lee la base. Se borra al terminar de medir.
Deno.serve(async (peticion) => {
  const tres = new URL(peticion.url).searchParams.get("hojas") === "3";
  const partidas = Array.from({ length: tres ? 80 : 8 }, (_, i) => ({
    descripcion: `Producto de prueba número ${i + 1}`,
    cantidad: 2,
    unitario: 100,
    importe: 200,
  }));
  const pdf = await crearPdf({
    folio: "PRUEBA1",
    fecha: "30-dic-2026",
    empresa: "Empresa inventada",
    partidas,
    subtotal: partidas.length * 200,
    total: partidas.length * 200,
    entrega: { fecha: "30/12/2026", recibe: "Persona", firma: LOGO },
  });
  return new Response(pdf, { headers: { "Content-Type": "application/pdf" } });
});
