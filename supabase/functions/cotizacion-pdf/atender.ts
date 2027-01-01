import { type Cotizacion, crearPdf } from "./pdf.ts";

class Rechazo extends Error {
  constructor(readonly estado: number, detalle: string) {
    super(detalle);
  }
}

// Con { folio, version } crea o entrega la cotización, con la sesión de quien la pide: la base decide si puede.
// Con { clave } crea el PDF final, sin entregarlo. La clave la crea la base para un folio y solo ella la
// conoce; aquí se usa la clave secreta del servidor.
export async function atender(
  peticion: Request,
  base: string,
  secreta?: string,
): Promise<Response> {
  let sesion: Record<string, string> = {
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
  const enBase = (funcion: string, datos: unknown) =>
    pedir(`rest/v1/rpc/${funcion}`, JSON.stringify(datos));

  let clave: string | undefined;
  try {
    const cuerpo = await peticion.json();
    // Con cualquier otra cosa no se responde el motivo del error.
    if (/^[0-9a-f-]{36}$/.test(cuerpo.clave)) clave = cuerpo.clave;
    if (clave) {
      if (!secreta) throw new Error("Falta la clave secreta del servidor");
      sesion = { apikey: secreta };
    }
    const datos: Cotizacion & { ruta: string; guardado: boolean } = await (clave
      ? await enBase("datos_final", { clave_pedida: clave })
      : await enBase("datos_cotizacion", {
        folio_pedido: cuerpo.folio,
        version_pedida: cuerpo.version, // Sin ella, la que está en uso.
      }))
      .json();
    const enArchivos = (ruta: unknown) =>
      `storage/v1/object/archivos/${ruta}`;
    const archivo = enArchivos(datos.ruta);
    let pdf: BodyInit | null = null;
    if (!datos.guardado) {
      if (datos.entrega?.firma) { // Llega la ruta; se dibuja la imagen.
        const firma = await pedir(enArchivos(datos.entrega.firma));
        datos.entrega.firma = new Uint8Array(await firma.arrayBuffer());
      }
      pdf = await crearPdf(datos);
      try {
        await pedir(archivo, pdf, "application/pdf");
      } catch (error) {
        // Otra petición lo guardó antes: vale ese.
        if (!(error instanceof Rechazo && error.estado === 409)) throw error;
        pdf = null;
      }
      await (clave
        ? enBase("anotar_final", { clave_pedida: clave })
        : enBase("anotar_cotizacion", { ruta_guardada: datos.ruta }));
    }
    if (clave) return new Response("Listo");
    pdf ??= (await pedir(archivo)).body;
    // Con "application/pdf", supabase_flutter lo leería como texto.
    return new Response(pdf, {
      headers: { "Content-Type": "application/octet-stream" },
    });
  } catch (error) {
    console.error(error);
    // El motivo, para la bitácora.
    if (clave) return new Response(String(error), { status: 500 });
    const estado = error instanceof Rechazo ? error.estado : 500;
    return estado === 401 || estado === 403
      ? new Response("Sin permiso", { status: 403 })
      : new Response("No se pudo crear el PDF", { status: 500 });
  }
}
