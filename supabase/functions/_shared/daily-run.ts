import { estimatedCostUsd, generateContent, jsonResponse, logDaily, modelName, type GeminiResult } from "./gemini.ts";

export type DailyItem = {
  id?: string;
  name?: string;
  category?: string;
  subcategory?: string;
  primaryColor?: string | null;
  secondaryColors?: string[];
  pattern?: string | null;
  material?: string | null;
  texture?: string | null;
  fit?: string | null;
  silhouette?: string | null;
  layeringRole?: string | null;
  formality?: string | null;
  seasons?: string[];
  warmth?: string | null;
  style?: string[];
  styleClassifications?: string[];
  compatibleColors?: string[];
  wearCount?: number;
  addedDaysAgo?: number;
};

type Piece = { itemId?: string; role?: string };
type Outfit = {
  intent?: string;
  name?: string;
  occasion?: string;
  style?: string;
  styleTags?: string[];
  explanation?: string;
  palette?: string[];
  layering?: string | null;
  weatherSuitability?: string | null;
  missingCategories?: string[];
  pieces?: Piece[];
};

export type DailyRequest = {
  occasion?: string | null;
  weather?: Record<string, unknown>;
  preferences?: Record<string, unknown>;
  history?: Record<string, unknown>;
  intents?: string[];
  refine?: {
    intent?: string;
    instruction?: string;
    current?: Piece[];
    keepIDs?: string[];
    avoidIDs?: string[];
    otherLookIDs?: string[];
  } | null;
  excludedIDs?: string[];
};

const roles = new Set(["outerwear", "top", "bottom", "footwear", "accessory"]);
const roleLimits: Record<string, number> = { outerwear: 1, top: 2, bottom: 1, footwear: 1, accessory: 2 };
const knownIntents = ["reliable", "discovery", "elevated"];
const intentBriefs: Record<string, string> = {
  reliable: "Best Match: the strongest combination for this person's style, wardrobe, and weather. The look they would trust first.",
  discovery: "Discover Something New: a creative but wearable combination that shows a new way to wear clothes they already own. Prefer an underused or recently added piece when it fits.",
  elevated: "Alternative Look: a different styling direction, silhouette, color palette, or formality. It must still suit the weather and occasion.",
};

const stylistBrief = `You are an experienced personal stylist. You build intentional outfits from a client's real wardrobe. You are not combining clothes at random.

Evaluate every outfit as a whole:
- Color harmony, including secondary colors. Use tonal, complementary, or neutral anchoring.
- Silhouette and proportion: balance volume on top against the bottom, and relaxed against structured.
- Texture and pattern. At most one bold pattern unless the patterns share scale and color.
- Formality stays within one step across the outfit.
- Layer only when the weather or occasion calls for it.
- Footwear only when the wardrobe contains shoes. Otherwise list "shoes" in missingCategories and do not invent a pair.
- Weather suitability. Every outfit must work for the same day.
- Variety. The three outfits must not be the same combination with one piece swapped when real alternatives exist.
- Recent wear, saved outfits, likes, dislikes, and swaps in the history.

Inventory rules:
- Use only clothing ids from the wardrobe JSON. Never invent garments, ids, colors, or details.
- An unworn item is not disliked. Underused pieces are opportunities.`;

function roleFor(category: string | undefined): string | null {
  switch ((category ?? "").toLowerCase()) {
    case "tops":
    case "top":
      return "top";
    case "bottoms":
    case "bottom":
      return "bottom";
    case "outerwear":
      return "outerwear";
    case "shoes":
    case "footwear":
      return "footwear";
    case "accessories":
    case "accessory":
      return "accessory";
    default:
      return null;
  }
}

function compact(item: DailyItem) {
  return {
    id: item.id,
    category: roleFor(item.category) ?? item.category ?? null,
    subcategory: item.subcategory ?? null,
    primaryColor: item.primaryColor ?? null,
    secondaryColors: item.secondaryColors ?? [],
    pattern: item.pattern ?? null,
    material: item.material ?? null,
    texture: item.texture ?? null,
    fit: item.fit ?? null,
    silhouette: item.silhouette ?? null,
    layeringRole: item.layeringRole ?? null,
    formality: item.formality ?? null,
    seasons: item.seasons ?? [],
    warmth: item.warmth ?? null,
    style: item.style ?? item.styleClassifications ?? [],
    compatibleColors: item.compatibleColors ?? [],
  };
}

function formalityRank(value: string | null | undefined): number | null {
  const key = (value ?? "").toLowerCase().replace(/[\s_-]/g, "");
  const ranks: Record<string, number> = { casual: 0, smartcasual: 1, office: 2, elevated: 3, formal: 4 };
  return key in ranks ? ranks[key] : null;
}

function shortlist(items: DailyItem[], body: DailyRequest, keep: Set<string>, avoid: Set<string>): DailyItem[] {
  const season = String((body.weather?.season as string | undefined) ?? "").toLowerCase();
  const band = String((body.weather?.band as string | undefined) ?? "").toLowerCase();
  const wantedWarmth = band === "cold" ? ["warm", "heavy"] : band === "cool" ? ["mild", "warm"] : band === "hot" ? ["light"] : ["light", "mild", "warm"];
  const score = (item: DailyItem) => {
    let value = 0;
    const seasons = (item.seasons ?? []).map((entry) => entry.toLowerCase());
    if (seasons.length === 0 || (season && seasons.includes(season))) value += 2;
    if (formalityRank(item.formality) == null) value += 1;
    const warmth = (item.warmth ?? "").toLowerCase();
    if (!warmth || wantedWarmth.includes(warmth)) value += 1;
    return value;
  };
  const quotas: Record<string, number> = { top: 8, bottom: 8, outerwear: 5, footwear: 4, accessory: 3 };
  const picked: DailyItem[] = [];
  const kept = items.filter((item) => item.id && keep.has(item.id));
  for (const role of Object.keys(quotas)) {
    const group = items
      .filter((item) => item.id && !keep.has(item.id) && !avoid.has(item.id) && roleFor(item.category) === role)
      .sort((left, right) => score(right) - score(left))
      .slice(0, quotas[role]);
    picked.push(...group);
  }
  const seen = new Set<string>();
  return [...kept, ...picked].filter((item) => {
    if (!item.id || seen.has(item.id)) return false;
    seen.add(item.id);
    return true;
  }).slice(0, 32);
}

function compactHistory(history: Record<string, unknown> | undefined) {
  const list = (key: string, count: number) => {
    const value = history?.[key];
    if (!Array.isArray(value)) return [];
    return value.slice(0, count).map((entry) => {
      const record = entry as { name?: string; itemIds?: string[]; daysAgo?: number };
      return {
        name: record.name ?? null,
        itemIds: (record.itemIds ?? []).slice(0, 6),
        ...(typeof record.daysAgo === "number" ? { daysAgo: record.daysAgo } : {}),
      };
    });
  };
  const strings = (key: string, count: number) => {
    const value = history?.[key];
    return Array.isArray(value) ? value.filter((entry) => typeof entry === "string").slice(0, count) : [];
  };
  return {
    liked: list("liked", 4),
    disliked: list("disliked", 4),
    saved: list("saved", 4),
    favorites: list("favorites", 4),
    recentlyWorn: list("recentlyWorn", 6),
    previousSuggestions: list("previousSuggestions", 3),
    frequentColors: strings("frequentColors", 6),
    preferredStyles: strings("preferredStyles", 6),
    recentlyAddedIds: strings("recentlyAddedIds", 6),
    underusedIds: strings("underusedIds", 6),
    replacedItemIds: strings("replacedItemIds", 8),
  };
}

const dailySchema = {
  type: "OBJECT",
  properties: {
    outfits: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          intent: { type: "STRING", enum: knownIntents },
          name: { type: "STRING" },
          occasion: { type: "STRING" },
          styleTags: { type: "ARRAY", items: { type: "STRING" } },
          pieces: {
            type: "ARRAY",
            items: {
              type: "OBJECT",
              properties: {
                itemId: { type: "STRING" },
                role: { type: "STRING", enum: ["outerwear", "top", "bottom", "footwear", "accessory"] },
              },
              required: ["itemId", "role"],
            },
          },
          explanation: { type: "STRING" },
          palette: { type: "ARRAY", items: { type: "STRING" } },
          layering: { type: "STRING", nullable: true },
          weatherSuitability: { type: "STRING" },
          missingCategories: { type: "ARRAY", items: { type: "STRING" } },
        },
        required: ["intent", "name", "pieces", "explanation"],
      },
    },
  },
  required: ["outfits"],
};

function prompt(body: DailyRequest, wardrobe: DailyItem[], intents: string[]): string {
  const refine = body.refine;
  const fresh = body.weather?.fresh !== false;
  const weatherLine = fresh
    ? "Every outfit must suit this weather."
    : "No live forecast is available. Dress for the season named in the weather object. Do not claim the outfits match a live forecast.";
  const task = refine
    ? `Restyle ONE outfit with the "${refine.intent}" intent.
Request: ${refine.instruction}
Current outfit: ${JSON.stringify(refine.current ?? [])}
Keep these ids exactly: ${JSON.stringify(refine.keepIDs ?? [])}
Do not use these ids: ${JSON.stringify(refine.avoidIDs ?? [])}
The other looks today use these ids. Avoid their main pieces when alternatives exist: ${JSON.stringify(refine.otherLookIDs ?? [])}
The result must differ from the current outfit.`
    : `Create exactly ${intents.length} outfits, one per intent, in this order: ${intents.join(", ")}.
${intents.map((intent) => `- ${intentBriefs[intent] ?? intent}`).join("\n")}
${weatherLine}
The outfits must be meaningfully different. Do not repeat the same top, bottom, or jacket when alternatives exist. Avoid combinations in recentlyWorn and previousSuggestions.`;

  return `${stylistBrief}

Occasion: ${body.occasion ?? "Everyday"}.

Weather, Celsius:
${JSON.stringify(body.weather ?? {})}

Preferences:
${JSON.stringify(body.preferences ?? {})}

History:
${JSON.stringify(compactHistory(body.history))}

Wardrobe. Choose only these ids:
${JSON.stringify(wardrobe.map(compact))}

Task:
${task}

Return intent, a 2 to 4 word name, pieces as {itemId, role} ordered outerwear then top then bottom, and one or two sentences on why the outfit works. Refer to pieces by color and category.`;
}

function sanitize(outfits: Outfit[], allowed: Map<string, DailyItem>, required: Set<string>, wardrobeRoles: Set<string>, occasion: string) {
  const signatures = new Set<string>();
  let invalidReferences = 0;
  const clean = outfits.flatMap((outfit) => {
    const seen = new Set<string>();
    const counts: Record<string, number> = {};
    const pieces = (outfit.pieces ?? []).flatMap((piece) => {
      const id = piece.itemId ?? "";
      const item = allowed.get(id);
      if (!item) {
        if (id) invalidReferences += 1;
        return [];
      }
      if (seen.has(id)) return [];
      const role = roleFor(item.category) ?? (roles.has(piece.role ?? "") ? piece.role! : null);
      if (!role) return [];
      if ((counts[role] ?? 0) >= (roleLimits[role] ?? 1)) return [];
      counts[role] = (counts[role] ?? 0) + 1;
      seen.add(id);
      return [{ itemId: id, role }];
    });
    for (const id of required) {
      if (seen.has(id)) continue;
      const item = allowed.get(id);
      const role = roleFor(item?.category);
      if (!item || !role) return [];
      pieces.push({ itemId: id, role });
    }
    if (wardrobeRoles.has("top") && !pieces.some((piece) => piece.role === "top")) return [];
    if (wardrobeRoles.has("bottom") && !pieces.some((piece) => piece.role === "bottom")) return [];
    const signature = pieces.map((piece) => piece.itemId).sort().join("|");
    if (signatures.has(signature)) return [];
    signatures.add(signature);
    const missing = new Set((outfit.missingCategories ?? []).map((value) => value.toLowerCase()));
    if (!wardrobeRoles.has("footwear")) missing.add("shoes");
    return [{
      intent: knownIntents.includes(outfit.intent ?? "") ? outfit.intent : null,
      name: outfit.name || "Outfit",
      occasion: outfit.occasion || occasion,
      styleTags: (outfit.styleTags ?? []).slice(0, 3),
      explanation: outfit.explanation || "",
      palette: (outfit.palette ?? []).slice(0, 4),
      layering: outfit.layering || null,
      weatherSuitability: outfit.weatherSuitability || null,
      missingCategories: [...missing],
      pieces,
    }];
  });
  return { outfits: clean, invalidReferences };
}

function failureKind(message: string): string {
  if (message.includes("timed out")) return "timeout";
  if (message.includes("HTTP 429")) return "rate-limit";
  if (message.includes("no text") || message.includes("JSON")) return "invalid-response";
  return "failed";
}

export async function runDaily(body: DailyRequest, wardrobe: DailyItem[]): Promise<Response> {
  const started = performance.now();
  const intents = (body.intents ?? knownIntents).filter((intent) => knownIntents.includes(intent));
  if (intents.length === 0) return jsonResponse({ error: "No styling intents requested." }, 400);
  const excluded = new Set(body.excludedIDs ?? []);
  const allowed = new Map(wardrobe.filter((item) => item.id && !excluded.has(item.id)).map((item) => [item.id as string, item]));
  if (allowed.size < 2) return jsonResponse({ error: "The closet does not have enough clothing to style." }, 400);
  const keep = new Set((body.refine?.keepIDs ?? []).filter((id) => allowed.has(id)));
  const avoid = new Set((body.refine?.avoidIDs ?? []).filter((id) => !keep.has(id)));
  const listed = shortlist([...allowed.values()], body, keep, avoid);
  const rolesPresent = new Set([...allowed.values()].map((item) => roleFor(item.category)).filter((role): role is string => !!role));
  logDaily({ phase: "ai-request-started", model: modelName(), shortlist: listed.length, wardrobe: allowed.size });
  let gemini: GeminiResult;
  try {
    gemini = await generateContent({
      contents: [{ role: "user", parts: [{ text: prompt(body, listed, intents) }] }],
      generationConfig: {
        responseMimeType: "application/json",
        responseSchema: dailySchema,
        maxOutputTokens: 1400,
      },
    }, 25_000);
  } catch (error) {
    const message = error instanceof Error ? error.message : "Styling failed.";
    logDaily({
      phase: "ai-request-failed",
      model: modelName(),
      failure: failureKind(message),
      providerStatus: message.slice(0, 180),
      durationMs: Math.round(performance.now() - started),
    });
    return jsonResponse({ error: message }, 502);
  }
  let parsed: { outfits?: Outfit[] };
  try {
    parsed = JSON.parse(gemini.text) as { outfits?: Outfit[] };
  } catch {
    logDaily({ phase: "ai-request-failed", model: gemini.model, failure: "invalid-response", durationMs: gemini.durationMs });
    return jsonResponse({ error: "Gemini returned invalid JSON." }, 502);
  }
  const usable = new Map([...allowed].filter(([id]) => !avoid.has(id)));
  const cleaned = sanitize(parsed.outfits ?? [], usable, keep, rolesPresent, body.occasion ?? "Everyday");
  const outfits = cleaned.outfits.slice(0, intents.length);
  const cost = estimatedCostUsd(gemini.inputTokens, gemini.outputTokens);
  logDaily({
    phase: outfits.length > 0 ? "ai-request-completed" : "ai-request-failed",
    failure: outfits.length > 0 ? null : "invalid-wardrobe-references",
    model: gemini.model,
    providerStatus: 200,
    durationMs: gemini.durationMs,
    inputTokens: gemini.inputTokens,
    outputTokens: gemini.outputTokens,
    estimatedCostUsd: cost,
    invalidReferences: cleaned.invalidReferences,
    outfits: outfits.length,
    retries: gemini.retries,
  });
  return jsonResponse({
    model: gemini.model,
    outfits,
    timing: {
      geminiMs: gemini.durationMs,
      inputTokens: gemini.inputTokens,
      outputTokens: gemini.outputTokens,
      estimatedCostUsd: cost,
      invalidReferences: cleaned.invalidReferences,
    },
  });
}
