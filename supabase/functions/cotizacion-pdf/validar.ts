import type { Cotizacion } from "./pdf.ts";

type Datos = Record<string, unknown>;

const objeto = (v: unknown, campo: string): Datos => {
  if (v && typeof v === "object" && !Array.isArray(v)) return v as Datos;
  throw new Error(`${campo} no es válido`);
};
const textos = (d: Datos, campos: string[], obligatorio = false) => {
  for (const campo of campos) {
    const v = d[campo];
    if (v == null && !obligatorio) continue;
    // 500 caracteres: con más, los datos del cliente no dejan lugar a la tabla.
    if (typeof v !== "string" || v.length > 500 || (obligatorio && !v.trim())) {
      throw new Error(`${campo} no es válido`);
    }
  }
};
const numeros = (d: Datos, campos: string[], obligatorio = false) => {
  for (const campo of campos) {
    if (d[campo] == null && !obligatorio) continue;
    if (!Number.isFinite(d[campo])) throw new Error(`${campo} no es válido`);
  }
};

// Un PDF con un total vacío parecería oficial: mejor no crearlo.
export function validar(cuerpo: unknown): Cotizacion {
  const c = objeto(cuerpo, "cotización");
  textos(c, ["folio", "fecha", "empresa"], true);
  textos(c, ["obra", "contacto", "correo", "telefono"]);
  numeros(c, ["subtotal", "total"], true);
  numeros(c, ["otros", "iva"]);
  if (!Array.isArray(c.partidas) || !c.partidas.length) {
    throw new Error("partidas no es válido");
  }
  for (const partida of c.partidas) {
    const p = objeto(partida, "partida");
    textos(p, ["descripcion"], true);
    numeros(p, ["cantidad", "unitario", "importe"]);
  }
  if (c.entrega != null) {
    const e = objeto(c.entrega, "entrega");
    textos(e, ["fecha", "recibe"], true);
    textos(e, ["telefono", "comentario"]);
    if (typeof e.firma !== "string" || !e.firma) {
      throw new Error("firma no es válido");
    }
  }
  return c as Cotizacion;
}
