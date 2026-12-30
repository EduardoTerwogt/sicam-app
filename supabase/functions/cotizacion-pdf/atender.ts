import { type Cotizacion, crearPdf } from "./pdf.ts";

class Rechazo extends Error {
  constructor(readonly estado: number, detalle: string) {
    super(detalle);
  }
}

// Recibe { folio } y la dirección de la base. Lee y guarda con la sesión de quien lo pide, así que la base decide
// si puede: esta función no usa ninguna clave propia.
export async function atender(
  peticion: Request,
  base: string,
): Promise<Response> {
  const sesion = {
    Authorization: peticion.headers.get("Authorization") ?? "",
    apikey: peticion.headers.get("apikey") ?? "",
  };
  const pedir = async (
    camino: string,
    body?: BodyInit,
    tipo = "application/json",
  ) => {
    const respuesta = await fetch(`${base}/${camino}`, {
      method: body ? "POST" : "GET",
      headers: { ...sesion, ...(body && { "Content-Type": tipo }) },
      body,
    });
    if (respuesta.ok) return respuesta;
    const detalle = await respuesta.text();
    // Storage responde 400 y pone el estado real en el cuerpo.
    const estado = /"statusCode":\s*"(\d+)"/.exec(detalle)?.[1];
    throw new Rechazo(Number(estado ?? respuesta.status), detalle);
  };

  try {
    const { folio } = await peticion.json();
    const datos: Cotizacion & { ruta: string; guardado: boolean } =
      await (await pedir(
        "rest/v1/rpc/datos_cotizacion",
        JSON.stringify({ folio_pedido: folio }),
      )).json();
    const archivo = `storage/v1/object/archivos/${datos.ruta}`;
    let pdf: BodyInit | null = null;
    if (!datos.guardado) {
      pdf = await crearPdf(datos);
      try {
        await pedir(archivo, pdf, "application/pdf");
      } catch (error) {
        // Otra petición lo guardó antes: vale ese.
        if (!(error instanceof Rechazo && error.estado === 409)) throw error;
        pdf = null;
      }
      await pedir(
        "rest/v1/rpc/anotar_cotizacion",
        JSON.stringify({ ruta_guardada: datos.ruta }),
      );
    }
    pdf ??= (await pedir(archivo)).body;
    // Con "application/pdf", supabase_flutter lo leería como texto.
    return new Response(pdf, {
      headers: { "Content-Type": "application/octet-stream" },
    });
  } catch (error) {
    console.error(error);
    const estado = error instanceof Rechazo ? error.estado : 500;
    return estado === 401 || estado === 403
      ? new Response("Sin permiso", { status: 403 })
      : new Response("No se pudo crear el PDF", { status: 500 });
  }
}
