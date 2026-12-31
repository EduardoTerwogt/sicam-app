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

Deno.test("si los datos del cliente no caben, no crea un PDF roto", async () => {
  const largo = { ...cotizacion(1), obra: "Obra ".repeat(800) };
  if (!await crearPdf(largo).catch(() => null)) return;
  throw new Error("lo creó");
});

// La base y los archivos, fingidos: qué responde cada dirección.
const pedir = async (respuestas: Record<string, () => Response>) => {
  const original = globalThis.fetch;
  const pedidas: string[] = [];
  globalThis.fetch = (url, opciones) => {
    const pedida = `${opciones?.method} ${String(url).split("/").at(-1)}`;
    pedidas.push(pedida);
    return Promise.resolve(respuestas[pedida]());
  };
  try {
    const respuesta = await atender(
      new Request("http://localhost", {
        method: "POST",
        body: JSON.stringify({ folio: "PRUEBA1" }),
      }),
      "http://base",
    );
    return {
      estado: respuesta.status,
      texto: await respuesta.text(),
      pedidas,
    };
  } finally {
    globalThis.fetch = original;
  }
};
const datos = (guardado: boolean) => () =>
  Response.json({ ...cotizacion(1), ruta: "PRUEBA1/v1.pdf", guardado });
const vacia = () => new Response(null, { status: 204 });
const repetido = () =>
  Response.json({ statusCode: "409", error: "Duplicate" }, { status: 400 });
const falla = (status: number) => () => new Response("falla", { status });
const LEER = "POST datos_cotizacion";
const ANOTAR = "POST anotar_cotizacion";

const peticiones: [
  string,
  Record<string, () => Response>,
  number,
  string,
][] = [
  [
    "lo crea, lo guarda y lo anota",
    {
      [LEER]: datos(false),
      "POST v1.pdf": vacia,
      [ANOTAR]: vacia,
    },
    200,
    "%PDF",
  ],
  [
    "ya guardado, entrega el mismo",
    {
      [LEER]: datos(true),
      "GET v1.pdf": () => new Response("guardado"),
    },
    200,
    "guardado",
  ],
  [
    "si otro lo guardó antes, entrega ese",
    {
      [LEER]: datos(false),
      "POST v1.pdf": repetido,
      [ANOTAR]: vacia,
      "GET v1.pdf": () => new Response("guardado"),
    },
    200,
    "guardado",
  ],
  ["sin permiso", { [LEER]: falla(403) }, 403, "Sin permiso"],
  [
    "si no se guarda, lo dice",
    {
      [LEER]: datos(false),
      "POST v1.pdf": falla(500),
    },
    500,
    "No se pudo",
  ],
];
for (const [nombre, respuestas, estado, inicio] of peticiones) {
  Deno.test(`petición: ${nombre}`, async () => {
    const r = await pedir(respuestas);
    if (r.estado !== estado || !r.texto.startsWith(inicio)) {
      throw new Error(`respondió ${r.estado}: ${r.texto.slice(0, 40)}`);
    }
    const faltan = Object.keys(respuestas).filter((p) =>
      !r.pedidas.includes(p)
    );
    if (faltan.length) throw new Error(`no pidió ${faltan}`);
  });
}
