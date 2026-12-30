import { crearPdf } from "./pdf.ts";

// ponytail: los datos llegan en la petición porque la base aún no existe; el
// ticket 12 los lee de ella.
Deno.serve(async (peticion) => {
  try {
    const pdf = await crearPdf(await peticion.json());
    return new Response(pdf, {
      headers: { "Content-Type": "application/pdf" },
    });
  } catch (error) {
    console.error(error);
    return new Response("No se pudo crear el PDF", { status: 400 });
  }
});
