import { atender } from "./atender.ts";

// Las claves secretas del proyecto las pone Supabase; no se configuran.
const secreta =
  JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default;

Deno.serve((peticion) =>
  atender(peticion, Deno.env.get("SUPABASE_URL")!, secreta)
);
