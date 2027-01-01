import fontkit from "@pdf-lib/fontkit";
import { PDFDocument } from "pdf-lib";
import { atender } from "./atender.ts";
import { crearPdf } from "./pdf.ts";
import { LOGO, NEGRITA, NORMAL } from "./recursos.ts";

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
const imagen = Uint8Array.from(atob(LOGO), (c) => c.charCodeAt(0));
const entrega = { fecha: "30/12/2026", recibe: "Persona", firma: imagen };

const casos: [string, Parameters<typeof crearPdf>[0], number][] = [
  ["30 productos en una hoja", cotizacion(30), 1],
  ["lo que no cabe pasa a la segunda", cotizacion(36), 2],
  ["tres hojas", cotizacion(80), 3],
  ["30 productos y firma", { ...cotizacion(30), entrega }, 2],
  ["firmada", { ...cotizacion(5), entrega }, 1],
  ["final de una entrega sin firma", {
    ...cotizacion(5),
    entrega: { ...entrega, firma: null },
  }, 1],
  ["datos y comentario al máximo", {
    ...cotizacion(5),
    obra: "Obra ".repeat(100),
    contacto: "Contacto ".repeat(55),
    entrega: { ...entrega, comentario: "Comentario ".repeat(45) },
  }, 2],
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

Deno.test("la letra tiene los símbolos de las medidas", () => {
  for (const letra of [NORMAL, NEGRITA]) {
    const fuente = fontkit.create(
      Uint8Array.from(atob(letra), (c) => c.charCodeAt(0)),
    );
    const faltan = [..."ñÑÁü½¼¾⅛⅜⅝⅞⅓⅔°²³×±Øµμ′″≤≥≈ΩΔ√"].filter((s) =>
      !fuente.hasGlyphForCodePoint(s.codePointAt(0)!)
    );
    if (faltan.length) throw new Error(`faltan ${faltan}`);
  }
});

// La base y los archivos, fingidos: qué responde cada dirección.
const pedir = async (
  respuestas: Record<string, () => Response>,
  cuerpo: unknown,
) => {
  const original = globalThis.fetch;
  const claves = new Set<string | null>();
  const pedidas: string[] = [];
  globalThis.fetch = (url, opciones) => {
    const pedida = `${opciones?.method} ${String(url).split("/").at(-1)}`;
    pedidas.push(pedida);
    claves.add(new Headers(opciones?.headers).get("apikey"));
    return Promise.resolve(respuestas[pedida]());
  };
  try {
    const respuesta = await atender(
      new Request("http://localhost", {
        method: "POST",
        headers: { apikey: "de la app" },
        body: JSON.stringify(cuerpo),
      }),
      "http://base",
      "secreta",
    );
    return {
      estado: respuesta.status,
      texto: await respuesta.text(),
      pedidas,
      claves: [...claves].join(),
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
const final = () =>
  Response.json({
    ...cotizacion(1),
    ruta: "PRUEBA1/final.pdf",
    entrega: { ...entrega, firma: "PRUEBA1/entrega/firma.png" },
  });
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
const finales: typeof peticiones = [
  [
    "crea el final con su firma, sin entregarlo",
    {
      "POST datos_final": final,
      "GET firma.png": () => new Response(imagen),
      "POST final.pdf": vacia,
      "POST anotar_final": vacia,
    },
    200,
    "Listo",
  ],
  [
    "si el final ya estaba guardado, solo lo anota",
    {
      "POST datos_final": final,
      "GET firma.png": () => new Response(imagen),
      "POST final.pdf": repetido,
      "POST anotar_final": vacia,
    },
    200,
    "Listo",
  ],
  [
    "sin la firma no hay final, y dice por qué",
    { "POST datos_final": final, "GET firma.png": falla(404) },
    500,
    "Error: falla",
  ],
];
const invalida: typeof peticiones[number] = [
  "con algo que no es una clave no dice el motivo",
  { [LEER]: falla(401) },
  403,
  "Sin permiso",
];
const todas = [
  ...peticiones.map((p) => [...p, { folio: "PRUEBA1" }, "de la app"] as const),
  ...finales.map((p) =>
    [...p, { clave: crypto.randomUUID() }, "secreta"] as const
  ),
  [...invalida, { clave: "x" }, "de la app"] as const,
];
for (const [nombre, respuestas, estado, inicio, cuerpo, clave] of todas) {
  Deno.test(`petición: ${nombre}`, async () => {
    const r = await pedir(respuestas, cuerpo);
    if (r.claves !== clave) throw new Error(`usó la clave ${r.claves}`);
    if (r.estado !== estado || !r.texto.startsWith(inicio)) {
      throw new Error(`respondió ${r.estado}: ${r.texto.slice(0, 40)}`);
    }
    const faltan = Object.keys(respuestas).filter((p) =>
      !r.pedidas.includes(p)
    );
    if (faltan.length) throw new Error(`no pidió ${faltan}`);
  });
}
