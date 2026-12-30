import { atender } from "./atender.ts";

Deno.serve((peticion) => atender(peticion, Deno.env.get("SUPABASE_URL")!));
