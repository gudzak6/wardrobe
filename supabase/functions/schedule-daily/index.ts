import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { requireUser } from "../_shared/auth.ts";
import { runDaily, type DailyItem, type DailyRequest } from "../_shared/daily-run.ts";
import { jsonResponse, logDaily } from "../_shared/gemini.ts";

const activeDays = positive(Deno.env.get("DAILY_ACTIVE_DAYS"), 14);
const aiLimit = positive(Deno.env.get("DAILY_AI_DAILY_LIMIT"), 3);
const batchLimit = positive(Deno.env.get("DAILY_SCHEDULER_BATCH"), 15);
const aiEnabled = (Deno.env.get("DAILY_AI_ENABLED") ?? "true") !== "false";

type ClothingRow = {
  id: string;
  name: string;
  category: string;
  subcategory: string | null;
  primary_color: string | null;
  secondary_colors: string[] | null;
  pattern: string | null;
  material: string | null;
  texture: string | null;
  fit: string | null;
  silhouette: string | null;
  layering_role: string | null;
  formality: string | null;
  seasons: string[] | null;
  warmth: string | null;
  style_tags: string[] | null;
  compatible_colors: string[] | null;
  status: string;
};

Deno.serve(async (request) => {
  if (request.method !== "POST") return jsonResponse({ error: "POST required." }, 405);
  const started = performance.now();
  logDaily({ phase: "scheduled-generation", scope: "request" });
  let body: Record<string, unknown> = {};
  try {
    body = await request.json();
  } catch {
    body = {};
  }

  const authorization = request.headers.get("Authorization") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const cronSecret = Deno.env.get("DAILY_CRON_SECRET") ?? "";
  const presentedCron = request.headers.get("x-cron-secret") ?? "";
  const isScheduler = (serviceKey.length > 0 && authorization === `Bearer ${serviceKey}`)
    || (cronSecret.length > 0 && presentedCron === cronSecret);
  if (isScheduler) {
    const result = await generateDue();
    logDaily({ phase: "scheduled-generation", scope: "due", durationMs: Math.round(performance.now() - started), ...result });
    return jsonResponse(result);
  }

  const user = await requireUser(request);
  if (user instanceof Response) return user;
  const result = await generateOne(user.id, body, { onDemand: true });
  return result;
});

async function generateDue() {
  if (!aiEnabled) return { generated: 0, skipped: "disabled" };
  const db = service();
  const since = new Date(Date.now() - activeDays * 86_400_000).toISOString();
  const { data, error } = await db
    .from("profiles")
    .select("id, timezone, last_active_at, styling_context")
    .gte("last_active_at", since)
    .limit(200);
  if (error) return { generated: 0, error: error.message };
  let generated = 0;
  let considered = 0;
  for (const profile of data ?? []) {
    if (generated >= batchLimit) break;
    const zone = safeZone(profile.timezone);
    const local = localParts(zone);
    if (local.hour < 4 || local.hour >= 6) continue;
    considered += 1;
    const response = await generateOne(profile.id, { timezone: zone }, { onDemand: false, db, day: local.day });
    if (response.status === 200) {
      const payload = await response.clone().json().catch(() => ({}));
      if (payload?.source === "gemini" && payload?.reused !== true) generated += 1;
    }
  }
  return { generated, considered };
}

async function generateOne(
  userID: string,
  body: Record<string, unknown>,
  options: { onDemand: boolean; db?: SupabaseClient; day?: string },
): Promise<Response> {
  if (!aiEnabled) {
    logDaily({ phase: "fallback-activation", reason: "disabled", userID });
    return jsonResponse({ skipped: "disabled" });
  }
  const db = options.db ?? service();
  const zone = safeZone(typeof body.timezone === "string" ? body.timezone : undefined);
  const day = options.day ?? localParts(zone).day;
  const occasion = typeof body.occasion === "string" && body.occasion.length > 0 ? body.occasion : "Everyday";
  const force = body.force === true;

  const { data: existing } = await db
    .from("daily_edits")
    .select("source, outfits, model, ai_attempts, weather")
    .eq("user_id", userID)
    .eq("day", day)
    .eq("occasion", occasion)
    .maybeSingle();

  if (existing?.source === "gemini" && Array.isArray(existing.outfits) && existing.outfits.length > 0 && !force) {
    return jsonResponse({ source: "gemini", model: existing.model, outfits: existing.outfits, reused: true, weather: existing.weather });
  }
  const attempts = typeof existing?.ai_attempts === "number" ? existing.ai_attempts : 0;
  if (force && attempts >= aiLimit) {
    logDaily({ phase: "fallback-activation", reason: "limit", userID, attempts });
    return jsonResponse({ skipped: "limit", attempts });
  }

  const { data: rows, error } = await db
    .from("clothing_items")
    .select("id, name, category, subcategory, primary_color, secondary_colors, pattern, material, texture, fit, silhouette, layering_role, formality, seasons, warmth, style_tags, compatible_colors, status")
    .eq("user_id", userID)
    .eq("status", "active");
  if (error) return jsonResponse({ error: error.message }, 500);
  const wardrobe = ((rows as ClothingRow[] | null) ?? []).filter((row) => row.name).map(toItem);
  if (wardrobe.length < 2) {
    logDaily({ phase: "fallback-activation", reason: "wardrobe-not-synced", userID, wardrobe: wardrobe.length });
    return jsonResponse({ skipped: "wardrobe" });
  }

  const context = await stylingContext(db, userID, body);
  const request: DailyRequest = {
    occasion,
    weather: context.weather,
    preferences: context.preferences,
    history: context.history,
    intents: Array.isArray(body.intents) ? body.intents.filter((intent) => typeof intent === "string") : undefined,
    refine: (body.refine ?? null) as DailyRequest["refine"],
    excludedIDs: Array.isArray(body.excludedIDs) ? body.excludedIDs.filter((id) => typeof id === "string") : [],
  };
  const generated = await runDaily(request, wardrobe);
  const payload = await generated.json();
  if (!generated.ok) {
    logDaily({ phase: "fallback-activation", reason: "ai-failed", userID, providerStatus: generated.status });
    return jsonResponse({ skipped: "ai", error: payload?.error ?? "Styling failed." }, 200);
  }
  const outfits = Array.isArray(payload.outfits) ? payload.outfits : [];
  if (outfits.length === 0) {
    logDaily({ phase: "fallback-activation", reason: "invalid-response", userID });
    return jsonResponse({ skipped: "empty" });
  }
  const timing = payload.timing ?? {};
  const { error: saveError } = await db.from("daily_edits").upsert({
    user_id: userID,
    day,
    occasion,
    source: "gemini",
    model: payload.model ?? null,
    outfits,
    weather: context.weather,
    weather_is_live: context.weather?.fresh !== false,
    ai_attempts: attempts + 1,
    input_tokens: timing.inputTokens ?? null,
    output_tokens: timing.outputTokens ?? null,
    estimated_cost_usd: timing.estimatedCostUsd ?? null,
    error: null,
    generated_at: new Date().toISOString(),
  }, { onConflict: "user_id,day,occasion" });
  if (saveError) return jsonResponse({ error: saveError.message }, 500);
  logDaily({ phase: "ai-recovery", userID, outfits: outfits.length, model: payload.model ?? null });
  return jsonResponse({
    source: "gemini",
    model: payload.model ?? null,
    outfits,
    reused: false,
    weather: context.weather,
    timing,
  });
}

async function stylingContext(db: SupabaseClient, userID: string, body: Record<string, unknown>) {
  const { data } = await db.from("profiles").select("styling_context").eq("id", userID).maybeSingle();
  const stored = (data?.styling_context ?? {}) as Record<string, unknown>;
  const storedWeather = record(stored.weather);
  const observed = typeof stored.observedAt === "string" ? Date.parse(stored.observedAt) : NaN;
  const freshStored = Number.isFinite(observed) && Date.now() - observed < 18 * 60 * 60 * 1000;
  const requested = record(body.weather);
  const weather = Object.keys(requested).length > 0 ? requested : { ...storedWeather, fresh: freshStored && storedWeather.fresh !== false };
  if (!freshStored && Object.keys(requested).length === 0) weather.fresh = false;
  const preferences = Object.keys(record(body.preferences)).length > 0 ? record(body.preferences) : record(stored.preferences);
  const history = Object.keys(record(body.history)).length > 0 ? record(body.history) : record(stored.history);
  return { weather, preferences, history };
}

function toItem(row: ClothingRow): DailyItem {
  return {
    id: row.id,
    name: row.name,
    category: row.category,
    subcategory: row.subcategory,
    primaryColor: row.primary_color,
    secondaryColors: row.secondary_colors ?? [],
    pattern: row.pattern,
    material: row.material,
    texture: row.texture,
    fit: row.fit,
    silhouette: row.silhouette,
    layeringRole: row.layering_role,
    formality: row.formality,
    seasons: row.seasons ?? [],
    warmth: row.warmth,
    style: row.style_tags ?? [],
    compatibleColors: row.compatible_colors ?? [],
  };
}

function service() {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) throw new Error("Supabase service role is not configured.");
  return createClient(url, key, { auth: { persistSession: false } });
}

function safeZone(value: string | undefined): string {
  if (!value) return "UTC";
  try {
    Intl.DateTimeFormat("en-US", { timeZone: value }).format(new Date());
    return value;
  } catch {
    return "UTC";
  }
}

function localParts(timeZone: string, now = new Date()) {
  const parts = Object.fromEntries(new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    hourCycle: "h23",
  }).formatToParts(now).map((part) => [part.type, part.value]));
  return { day: `${parts.year}-${parts.month}-${parts.day}`, hour: Number(parts.hour) };
}

function record(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value) ? value as Record<string, unknown> : {};
}

function positive(value: string | undefined, fallback: number): number {
  const parsed = Number(value);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : fallback;
}
