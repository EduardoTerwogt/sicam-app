import { crearPdf } from "./pdf.ts";
import { validar } from "./validar.ts";

// Supabase ya comprobó la firma del token (verify_jwt); falta descartar la
// clave pública de la app, que también es un token válido.
function esPersonal(peticion: Request): boolean {
  const token = peticion.headers.get("Authorization")?.split(".")[1] ?? "";
  try {
    const { role } = JSON.parse(
      atob(token.replaceAll("-", "+").replaceAll("_", "/")),
    );
    return role === "authenticated" || role === "service_role";
  } catch {
    return false;
  }
}

// ponytail: los datos llegan en la petición porque la base aún no existe; el
// ticket 12 los lee de ella y deja pasar solo al vendedor.
export async function atender(peticion: Request): Promise<Response> {
  if (!esPersonal(peticion)) {
    return new Response("Sin permiso", { status: 403 });
  }
  try {
    const pdf = await crearPdf(validar(await peticion.json()));
    return new Response(pdf, {
      headers: { "Content-Type": "application/pdf" },
    });
  } catch (error) {
    console.error(error);
    return new Response("No se pudo crear el PDF", { status: 400 });
  }
}
