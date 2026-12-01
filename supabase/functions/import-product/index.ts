import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { requireUser } from "../_shared/auth.ts";
import { jsonResponse } from "../_shared/gemini.ts";
import { fetchPublic } from "../_shared/public-fetch.ts";

Deno.serve(async (request) => {
  if (request.method !== "POST") return jsonResponse({ error: "POST required." }, 405);
  const user = await requireUser(request);
  if (user instanceof Response) return user;

  let body: { url?: string; kind?: string };
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ outcome: "rejected", reason: "Enter a product page link." }, 400);
  }

  const kind = body.kind === "image" ? "image" : "page";
  const result = await fetchPublic(body.url ?? "", kind, Date.now());
  return jsonResponse(result);
});
