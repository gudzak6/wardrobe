import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { requireUser } from "../_shared/auth.ts";
import { generateContent, jsonResponse, modelName, type GeminiResult } from "../_shared/gemini.ts";

type Item = {
  id?: string;
  name?: string;
  category?: string;
  subcategory?: string;
  brand?: string | null;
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
  styleClassifications?: string[];
  style?: string[];
  compatibleColors?: string[];
  wearCount?: number;
  addedDaysAgo?: number;
  flags?: string[];
  uncertain?: string[];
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
  adjustments?: string | null;
  missingCategories?: string[];
  pieces?: Piece[];
};

type Refinement = {
  intent?: string;
  instruction?: string;
  current?: Piece[];
  keepIDs?: string[];
  avoidIDs?: string[];
  otherLookIDs?: string[];
};

type AnchorPiece = { itemId?: string; role?: string; pairing?: string };
type AnchorOutfit = {
  rank?: string;
  name?: string;
  occasion?: string;
  style?: string;
  styleTags?: string[];
  pieces?: AnchorPiece[];
  whyItWorks?: string;
  palette?: string[];
  layering?: string | null;
  tips?: string[];
  missingCategories?: string[];
};
type AnchorAnalysis = {
  summary?: string;
  statement?: string;
  colorStrategy?: string;
  aesthetic?: string[];
};
type AnchorRefinement = {
  rank?: string;
  instruction?: string;
  current?: Piece[];
  keepIDs?: string[];
  avoidIDs?: string[];
  otherLookIDs?: string[];
};

type Body = {
  mode?: string;
  anchorId?: string;
  preference?: string | null;
  instruction?: string | null;
  anchorRefine?: AnchorRefinement | null;
  items?: Item[];
  occasion?: string | null;
  aesthetics?: string[];
  season?: string | null;
  temperature?: string | null;
  preferredColors?: string[];
  requiredIDs?: string[];
  excludedIDs?: string[];
  lockedIDs?: string[];
  layering?: string | null;
  count?: number;
  weather?: Record<string, unknown>;
  preferences?: Record<string, unknown>;
  history?: Record<string, unknown>;
  intents?: string[];
  refine?: Refinement | null;
};

const roles = new Set(["outerwear", "top", "bottom", "footwear", "accessory"]);
const roleLimits: Record<string, number> = { outerwear: 1, top: 2, bottom: 1, footwear: 1, accessory: 2 };
const intentBriefs: Record<string, string> = {
  reliable: "Reliable: a cohesive, practical outfit that fits the wearer's established style. The look they would trust on a busy morning.",
  elevated: "Elevated: more polished and intentional. Use deliberate color relationships, texture contrast, and considered layering, still right for the occasion.",
  discovery: "Discovery: a creative but wearable combination the wearer has not tried, ideally built around a recently added or underused piece. It must be as wearable and occasion-appropriate as the others; never odd for the sake of variety.",
};

const stylistBrief = `You are an experienced personal stylist with deep expertise in contemporary menswear and womenswear, color theory, garment proportion, fabric and texture, pattern mixing, layering, and dressing for weather. You build intentional outfits from a client's real wardrobe.

Evaluate every outfit as a whole before choosing it:
- Primary and secondary colors, harmony and contrast (tonal, complementary, neutral anchoring).
- Fit and silhouette: balance relaxed against structured, and volume on top against the bottom.
- Fabric and texture pairing, and whether patterns compete. At most one bold pattern unless they clearly share scale and color.
- Formality: every piece must sit within one step of the occasion's formality.
- Layering: add a layer only when the weather or occasion calls for it. No unnecessary layers.
- Temperature, precipitation, wind, and season: match garment warmth to the forecast.
- The client's style preferences, favorite and saved outfits, liked and disliked looks, and recent wear.

Inventory rules:
- Use only clothing ids from the wardrobe JSON. Never invent garments, ids, colors, or details.
- Fields listed under "uncertain" may be wrong. Do not rely on them; describe those pieces cautiously.
- There is no footwear unless the wardrobe contains footwear items. When none exists, put "shoes" in missingCategories and never describe specific shoes as part of the outfit. You may say what kind of shoe would finish it.
- An item that has not been worn is not disliked. Underused pieces are opportunities.`;

function compact(item: Item) {
  return {
    id: item.id,
    name: item.name,
    category: item.category,
    subcategory: item.subcategory,
    brand: item.brand ?? null,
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
    wearCount: item.wearCount ?? null,
    addedDaysAgo: item.addedDaysAgo ?? null,
    flags: item.flags ?? [],
    uncertain: item.uncertain ?? [],
  };
}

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

const dailySchema = {
  type: "OBJECT",
  properties: {
    outfits: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          intent: { type: "STRING", enum: ["reliable", "elevated", "discovery"] },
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

function dailyPrompt(body: Body, wardrobe: Item[], intents: string[]): string {
  const refine = body.refine;
  const task = refine
    ? `Restyle ONE outfit with the "${refine.intent}" intent.
Request: ${refine.instruction}
Current outfit: ${JSON.stringify(refine.current ?? [])}
Keep these ids exactly: ${JSON.stringify(refine.keepIDs ?? [])}
Do not use these ids: ${JSON.stringify(refine.avoidIDs ?? [])}
The other two looks today use these ids. Avoid reusing their main pieces when good alternatives exist: ${JSON.stringify(refine.otherLookIDs ?? [])}
The result must differ from the current outfit.`
    : `Create exactly ${intents.length} outfits for today, one per styling intent, in this order: ${intents.join(", ")}.
${intents.map((intent) => `- ${intentBriefs[intent] ?? intent}`).join("\n")}
The outfits must be meaningfully different. Do not repeat the same top, bottom, or jacket across all of them when alternatives exist. Avoid combinations listed in recentlyWorn and previousSuggestions when good alternatives exist. Use recently added pieces when they suit the brief.`;

  return `${stylistBrief}

Occasion: ${body.occasion ?? "Everyday"}. Every outfit must suit this occasion.

Weather (temperatures in Celsius; band is the overall feel and may have been chosen by the client):
${JSON.stringify(body.weather ?? {})}

Client preferences:
${JSON.stringify(body.preferences ?? {})}

Client history (ids refer to the wardrobe):
${JSON.stringify(compactHistory(body.history))}

Wardrobe, shortlisted for today's weather and occasion. Choose only from these ids:
${JSON.stringify(wardrobe.map(slimPiece))}

Task:
${task}

For each outfit return only:
- intent and a 2 to 4 word name.
- pieces as {itemId}, ordered outerwear, top, bottom. Each outfit needs a top and a bottom. At most one outerwear piece.
- explanation: one or two sentences on why the outfit works together (color, proportion, texture, formality). Refer to pieces by color and category. No per-piece notes and no generic phrases such as "effortlessly stylish".`;
}

function sanitize(
  outfits: Outfit[],
  allowed: Map<string, Item>,
  excluded: Set<string>,
  required: Set<string>,
  wardrobeRoles: Set<string>,
  fallbackOccasion: string,
) {
  const signatures = new Set<string>();
  return outfits.flatMap((outfit) => {
    const seen = new Set<string>();
    const counts: Record<string, number> = {};
    const pieces = (outfit.pieces ?? []).flatMap((piece) => {
      const id = piece.itemId ?? "";
      const item = allowed.get(id);
      if (!item || excluded.has(id) || seen.has(id)) return [];
      const role = roleFor(item.category) ?? (roles.has(piece.role ?? "") ? piece.role! : null);
      if (!role) return [];
      if ((counts[role] ?? 0) >= (roleLimits[role] ?? 1)) return [];
      counts[role] = (counts[role] ?? 0) + 1;
      seen.add(id);
      return [{ itemId: id, role, name: item.name }];
    });
    for (const id of required) {
      if (seen.has(id)) continue;
      const item = allowed.get(id);
      const role = roleFor(item?.category);
      if (!item || !role) return [];
      pieces.push({ itemId: id, role, name: item.name });
    }
    if (wardrobeRoles.has("top") && !pieces.some((piece) => piece.role === "top")) return [];
    if (wardrobeRoles.has("bottom") && !pieces.some((piece) => piece.role === "bottom")) return [];
    const signature = pieces.map((piece) => piece.itemId).sort().join("|");
    if (signatures.has(signature)) return [];
    signatures.add(signature);

    const missing = new Set((outfit.missingCategories ?? []).map((value) => value.toLowerCase()));
    if (!wardrobeRoles.has("footwear")) missing.add("shoes");
    return [{
      intent: outfit.intent ?? null,
      name: outfit.name || "Outfit",
      occasion: outfit.occasion || fallbackOccasion,
      style: outfit.style || (outfit.styleTags ?? [])[0] || "",
      styleTags: (outfit.styleTags ?? []).slice(0, 3),
      explanation: outfit.explanation || "",
      palette: (outfit.palette ?? []).slice(0, 4),
      layering: outfit.layering || null,
      weatherSuitability: outfit.weatherSuitability || null,
      adjustments: outfit.adjustments || null,
      missingCategories: [...missing],
      pieces,
    }];
  });
}

const anchorRanks = ["best-match", "alternative", "creative"];
const anchorRankBriefs: Record<string, string> = {
  "best-match": "Best match: the strongest overall styling for the selected garment. The combination a professional stylist would recommend first.",
  alternative: "Alternative: a different but equally wearable direction, for example a different color story, formality, or silhouette.",
  creative: "Creative interpretation: a more interesting combination that adds variety, contrast, or an underused piece, without sacrificing style or practicality.",
};
const preferenceBriefs: Record<string, string> = {
  "ai-decides": "No preference. Choose the occasions and formality that suit the selected garment best.",
  casual: "Casual: relaxed, weekend-appropriate looks.",
  elevated: "Elevated: polished, intentional looks with considered layering and texture.",
  "going-out": "Going out: evening looks for dinner, drinks, or an event; sharper than casual.",
  work: "Work: office-appropriate looks; business casual unless the garment demands more.",
};

const anchorSchema = {
  type: "OBJECT",
  properties: {
    anchorId: { type: "STRING" },
    outfits: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: {
          rank: { type: "STRING", enum: anchorRanks },
          name: { type: "STRING" },
          occasion: { type: "STRING" },
          style: { type: "STRING" },
          styleTags: { type: "ARRAY", items: { type: "STRING" } },
          pieces: {
            type: "ARRAY",
            items: {
              type: "OBJECT",
              properties: { itemId: { type: "STRING" } },
              required: ["itemId"],
            },
          },
          whyItWorks: { type: "STRING" },
        },
        required: ["rank", "name", "pieces", "whyItWorks"],
      },
    },
    limitation: { type: "STRING", nullable: true },
  },
  required: ["anchorId", "outfits"],
};

function anchorPrompt(body: Body, wardrobe: Item[], anchor: Item): string {
  const refine = body.anchorRefine;
  const preference = preferenceBriefs[body.preference ?? "ai-decides"] ?? preferenceBriefs["ai-decides"];
  const task = refine
    ? `Refine ONE outfit (rank "${refine.rank}") around the selected garment.
Request: ${refine.instruction}
Current outfit: ${JSON.stringify(refine.current ?? [])}
Keep these ids exactly: ${JSON.stringify(refine.keepIDs ?? [])}
Do not use these ids: ${JSON.stringify(refine.avoidIDs ?? [])}
The other looks use these ids. Avoid repeating their main pieces when good alternatives exist: ${JSON.stringify(refine.otherLookIDs ?? [])}
Change only the pieces needed to satisfy the request. The result must differ from the current outfit. Return exactly one outfit with the same rank.`
    : `Recommend exactly three distinct outfits built around the selected garment, ranked by overall styling compatibility, in this order:
${anchorRanks.map((rank) => `- ${anchorRankBriefs[rank]}`).join("\n")}
The three outfits must be meaningfully different: do not reuse the same supporting top, bottom, and outerwear combination. Avoid combinations in recentlyWorn and previousSuggestions when good alternatives exist.
If the wardrobe cannot support three good outfits, return fewer and explain why in "limitation". Never pad with weak combinations.`;

  return `${stylistBrief}

You are styling one specific garment the client selected. Study it first:
- Is it a statement piece (bold graphic, strong pattern, saturated color, distinctive texture) or a supporting basic? A statement piece should lead; pair it with understated, supporting garments. A basic can carry more interesting partners.
- Its primary and secondary colors and which colors harmonize with it (neutral anchors, tonal, complementary, analogous).
- Its pattern scale, fabric weight and texture, fit and silhouette, formality, season, and the aesthetic it signals (for example heritage, preppy, workwear, minimalist, tailored).
Then evaluate which wardrobe pieces best complement it. Consider color harmony, pattern compatibility, proportion, fit, texture, formality, layering, season, weather, aesthetic, and the client's history. Never choose pieces at random.

Selected garment (must appear in every outfit; never substitute it):
${JSON.stringify(slimPiece(anchor))}

Styling preference: ${preference}
${body.instruction ? `Client note: ${body.instruction}` : "No extra note from the client."}

Weather (temperatures in Celsius; may be a client-selected estimate):
${JSON.stringify(body.weather ?? {})}

Client preferences:
${JSON.stringify(body.preferences ?? {})}

Client history (ids refer to the wardrobe):
${JSON.stringify(compactHistory(body.history))}

Wardrobe, shortlisted for this garment. Choose only from these ids:
${JSON.stringify(wardrobe.map(slimPiece))}

Task:
${task}

Return only:
- anchorId: the selected garment id.
- outfits: for each, rank, a 2 to 4 word name, pieces as {itemId} including the selected garment, and whyItWorks (one or two sentences on the outfit as a whole: color, proportion, texture, formality). Refer to pieces by color and category. No per-piece explanations.
- limitation: null, or one sentence when fewer than three outfits are possible.`;
}

function sanitizeAnchor(
  outfits: AnchorOutfit[],
  allowed: Map<string, Item>,
  anchorId: string,
  keep: Set<string>,
  wardrobeRoles: Set<string>,
) {
  const signatures = new Set<string>();
  return outfits.flatMap((outfit) => {
    const seen = new Set<string>();
    const counts: Record<string, number> = {};
    const pieces = (outfit.pieces ?? []).flatMap((piece) => {
      const id = piece.itemId ?? "";
      const item = allowed.get(id);
      if (!item || seen.has(id)) return [];
      const role = roleFor(item.category);
      if (!role) return [];
      if ((counts[role] ?? 0) >= (roleLimits[role] ?? 1)) return [];
      counts[role] = (counts[role] ?? 0) + 1;
      seen.add(id);
      return [{ itemId: id, role, pairing: (piece.pairing ?? "").trim() || null }];
    });
    if (!seen.has(anchorId)) return [];
    if ([...keep].some((id) => !seen.has(id))) return [];
    if (wardrobeRoles.has("top") && !pieces.some((piece) => piece.role === "top")) return [];
    if (wardrobeRoles.has("bottom") && !pieces.some((piece) => piece.role === "bottom")) return [];
    const signature = pieces.map((piece) => piece.itemId).sort().join("|");
    if (signatures.has(signature)) return [];
    signatures.add(signature);
    const missing = new Set((outfit.missingCategories ?? []).map((value) => value.toLowerCase()));
    if (!wardrobeRoles.has("footwear")) missing.add("shoes");
    return [{
      rank: anchorRanks.includes(outfit.rank ?? "") ? outfit.rank : null,
      name: outfit.name || "Outfit",
      occasion: outfit.occasion || null,
      style: outfit.style || (outfit.styleTags ?? [])[0] || "",
      styleTags: (outfit.styleTags ?? []).slice(0, 3),
      whyItWorks: outfit.whyItWorks || "",
      palette: (outfit.palette ?? []).slice(0, 4),
      layering: outfit.layering || null,
      tips: (outfit.tips ?? []).filter((tip) => tip.trim()).slice(0, 2),
      missingCategories: [...missing],
      pieces,
    }];
  });
}

function slimPiece(item: Item) {
  return {
    id: item.id,
    category: roleFor(item.category) ?? item.category ?? null,
    color: item.primaryColor ?? null,
    fit: item.fit ?? null,
    material: item.material ?? null,
    pattern: item.pattern ?? null,
    formality: item.formality ?? null,
  };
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
    recentlyWorn: list("recentlyWorn", 6),
    previousSuggestions: list("previousSuggestions", 3),
    frequentColors: strings("frequentColors", 6),
    preferredStyles: strings("preferredStyles", 6),
    recentlyAddedIds: strings("recentlyAddedIds", 6),
    underusedIds: strings("underusedIds", 6),
  };
}

function formalityRank(value: string | null | undefined): number | null {
  const key = (value ?? "").toLowerCase().replace(/[\s_-]/g, "");
  const ranks: Record<string, number> = { casual: 0, smartcasual: 1, office: 2, elevated: 3, formal: 4 };
  return key in ranks ? ranks[key] : null;
}

function targetFormality(preference: string | null | undefined, anchor: Item): number {
  const key = (preference ?? "").toLowerCase();
  if (key.includes("work") || key.includes("office")) return 2;
  if (key.includes("elevated") || key.includes("going") || key.includes("dinner")) return 3;
  if (key.includes("formal")) return 4;
  if (key.includes("casual")) return 0;
  return formalityRank(anchor.formality) ?? 1;
}

/** Keeps the selected garment and the most compatible pieces, with variety across categories. */
function shortlist(items: Item[], anchor: Item, body: Body, keep: Set<string>, avoid: Set<string>): Item[] {
  const season = String((body.weather?.season as string | undefined) ?? "").toLowerCase();
  const band = String((body.weather?.band as string | undefined) ?? "").toLowerCase();
  const wantedWarmth = band === "cold" ? ["warm", "heavy"] : band === "cool" ? ["mild", "warm"] : band === "hot" ? ["light"] : ["light", "mild", "warm"];
  const formality = targetFormality(body.preference ?? body.occasion, anchor);
  const score = (item: Item) => {
    let value = 0;
    const seasons = (item.seasons ?? []).map((entry) => entry.toLowerCase());
    if (seasons.length === 0 || (season && seasons.includes(season))) value += 2;
    const rank = formalityRank(item.formality);
    if (rank == null) value += 1;
    else if (Math.abs(rank - formality) <= 1) value += 2;
    const warmth = (item.warmth ?? "").toLowerCase();
    if (!warmth || wantedWarmth.includes(warmth)) value += 1;
    return value;
  };
  const required = items.filter((item) => item.id && (item.id === anchor.id || keep.has(item.id)));
  const quotas: Record<string, number> = { top: 8, bottom: 8, outerwear: 5, footwear: 4, accessory: 3 };
  const picked: Item[] = [];
  for (const role of Object.keys(quotas)) {
    const group = items
      .filter((item) => item.id && item.id !== anchor.id && !keep.has(item.id) && !avoid.has(item.id) && roleFor(item.category) === role)
      .sort((left, right) => score(right) - score(left))
      .slice(0, quotas[role]);
    picked.push(...group);
  }
  const seen = new Set<string>();
  return [...required, ...picked].filter((item) => {
    if (!item.id || seen.has(item.id)) return false;
    seen.add(item.id);
    return true;
  }).slice(0, 32);
}

function report(mode: string, started: number, initMs: number, filterMs: number, gemini: GeminiResult, counts: { shortlist: number; wardrobe: number }) {
  const timing = {
    event: "stylist",
    mode,
    model: gemini.model,
    initMs: Math.round(initMs),
    filterMs: Math.round(filterMs),
    geminiMs: gemini.durationMs,
    ttftMs: null,
    inputTokens: gemini.inputTokens,
    outputTokens: gemini.outputTokens,
    retries: gemini.retries,
    shortlist: counts.shortlist,
    wardrobe: counts.wardrobe,
    totalMs: Math.round(performance.now() - started),
  };
  console.log(JSON.stringify(timing));
  return timing;
}

Deno.serve(async (request) => {
  const started = performance.now();
  if (request.method !== "POST") return jsonResponse({ error: "POST required." }, 405);
  const user = await requireUser(request);
  if (user instanceof Response) return user;

  let body: Body;
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Expected a JSON body." }, 400);
  }

  const items = (body.items ?? []).filter((item) => item.id && item.name);
  const excluded = new Set(body.excludedIDs ?? []);
  const allowed = new Map(items.filter((item) => !excluded.has(item.id as string)).map((item) => [item.id as string, item]));
  if (allowed.size < 2) {
    return jsonResponse({ error: "The closet does not have enough clothing to style." }, 400);
  }
  const wardrobe = [...allowed.values()];
  const initMs = performance.now() - started;
  const wardrobeRoles = new Set(wardrobe.map((item) => roleFor(item.category)).filter((role): role is string => !!role));

  if (body.mode === "anchor") {
    const anchorId = body.anchorId ?? "";
    const anchorItem = allowed.get(anchorId);
    if (!anchorItem || !roleFor(anchorItem.category)) {
      return jsonResponse({ error: "The selected garment is not in the active wardrobe." }, 400);
    }
    const refine = body.anchorRefine ?? null;
    const keep = new Set([anchorId, ...(refine?.keepIDs ?? []).filter((id) => allowed.has(id))]);
    const avoid = new Set((refine?.avoidIDs ?? []).filter((id) => !keep.has(id)));
    const filterStarted = performance.now();
    const listed = shortlist(wardrobe, anchorItem, body, keep, avoid);
    const filterMs = performance.now() - filterStarted;
    try {
      const gemini = await generateContent({
        contents: [{ role: "user", parts: [{ text: anchorPrompt(body, listed, anchorItem) }] }],
        generationConfig: {
          temperature: refine ? 0.8 : 0.55,
          responseMimeType: "application/json",
          responseSchema: anchorSchema,
        },
      });
      const timing = report("anchor", started, initMs, filterMs, gemini, { shortlist: listed.length, wardrobe: wardrobe.length });
      const parsed = JSON.parse(gemini.text) as { analysis?: AnchorAnalysis; outfits?: AnchorOutfit[]; limitation?: string | null };
      const usable = new Map([...allowed].filter(([id]) => !avoid.has(id)));
      const outfits = sanitizeAnchor(parsed.outfits ?? [], usable, anchorId, keep, wardrobeRoles).slice(0, refine ? 1 : 3);
      return jsonResponse({
        model: modelName(),
        anchorId,
        analysis: parsed.analysis ?? null,
        outfits,
        limitation: parsed.limitation || null,
        timing,
      });
    } catch (error) {
      const message = error instanceof Error ? error.message : "Styling failed.";
      return jsonResponse({ error: message }, 502);
    }
  }

  if (body.mode === "daily") {
    const known = ["reliable", "elevated", "discovery"];
    const intents = (body.intents ?? known).filter((intent) => known.includes(intent));
    if (intents.length === 0) return jsonResponse({ error: "No styling intents requested." }, 400);
    const keep = new Set((body.refine?.keepIDs ?? []).filter((id) => allowed.has(id)));
    const avoid = new Set((body.refine?.avoidIDs ?? []).filter((id) => !keep.has(id)));
    const filterStarted = performance.now();
    const standIn = wardrobe.find((item) => roleFor(item.category) === "top") ?? wardrobe[0];
    const listed = shortlist(wardrobe, standIn, body, keep, avoid);
    const filterMs = performance.now() - filterStarted;
    try {
      const gemini = await generateContent({
        contents: [{ role: "user", parts: [{ text: dailyPrompt(body, listed, intents) }] }],
        generationConfig: {
          temperature: body.refine ? 0.8 : 0.6,
          responseMimeType: "application/json",
          responseSchema: dailySchema,
        },
      });
      const timing = report("daily", started, initMs, filterMs, gemini, { shortlist: listed.length, wardrobe: wardrobe.length });
      const parsed = JSON.parse(gemini.text) as { outfits?: Outfit[] };
      const usable = new Map([...allowed].filter(([id]) => !avoid.has(id)));
      const outfits = sanitize(parsed.outfits ?? [], usable, excluded, keep, wardrobeRoles, body.occasion ?? "Everyday")
        .slice(0, intents.length);
      return jsonResponse({ model: modelName(), outfits, timing });
    } catch (error) {
      const message = error instanceof Error ? error.message : "Styling failed.";
      return jsonResponse({ error: message }, 502);
    }
  }

  const required = new Set((body.requiredIDs ?? []).filter((id) => allowed.has(id)));
  const locked = new Set((body.lockedIDs ?? []).filter((id) => allowed.has(id)));
  const count = Math.min(Math.max(body.count ?? 3, 1), 5);

  const prompt = `${stylistBrief}

Build ${count} outfits from this wardrobe only.
Rules:
- Each outfit needs a top and a bottom when both exist in the wardrobe.
- Add outerwear only when the occasion, temperature, or layering preference calls for it.
- Add footwear or an accessory only when that category is present and it helps the outfit.
- Include every required id and every locked id.
- Keep formality coherent.
- Make the outfits meaningfully different.
- Explanations name the actual garments, say why the combination works, and stay under 50 words.

Wardrobe:
${JSON.stringify(wardrobe.map(slimPiece))}

Preferences:
${JSON.stringify({
    occasion: body.occasion ?? null,
    aesthetics: body.aesthetics ?? [],
    season: body.season ?? null,
    temperature: body.temperature ?? null,
    preferredColors: body.preferredColors ?? [],
    requiredIDs: [...required],
    lockedIDs: [...locked],
    layering: body.layering ?? "as needed",
  })}

Return JSON: {"outfits":[{"name":"","occasion":"","style":"","explanation":"","layering":"","adjustments":"","missingCategories":[],"pieces":[{"itemId":"","role":"top"}]}]}
role is one of outerwear, top, bottom, footwear, accessory.`;

  try {
    const gemini = await generateContent({
      contents: [{ role: "user", parts: [{ text: prompt }] }],
      generationConfig: { temperature: 0.7, responseMimeType: "application/json" },
    });
    const parsed = JSON.parse(gemini.text) as { outfits?: Outfit[] };
    const outfits = sanitize(parsed.outfits ?? [], allowed, excluded, required, wardrobeRoles, body.occasion ?? "everyday")
      .slice(0, count);
    return jsonResponse({ model: modelName(), outfits });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Styling failed.";
    return jsonResponse({ error: message }, 502);
  }
});
