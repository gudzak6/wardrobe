export type ComponentScores = {
  uniqueness: number | null;
  versatility: number | null;
  style: number | null;
  gap: number | null;
  value: number | null;
};

const WEIGHTS: Record<keyof ComponentScores, number> = {
  uniqueness: 0.25,
  versatility: 0.25,
  style: 0.20,
  gap: 0.20,
  value: 0.10,
};

export type SanitizedOutfit = {
  name: string;
  itemIds: string[];
  alreadyPossible: boolean;
  note: string;
};

export type SanitizedAnalysis = {
  recommendation: "buy" | "consider" | "skip";
  scores: ComponentScores & { overall: number };
  summary: string;
  reasonsToBuy: string[];
  reasonsToSkip: string[];
  similarItemIds: string[];
  compatibleItemIds: string[];
  outfits: SanitizedOutfit[];
  newCombinationCount: number;
  alreadyPossibleCount: number;
  gap: string | null;
  confidence: number | null;
  missing: string[];
};

export function overallScore(scores: ComponentScores): number {
  let weighted = 0;
  let weight = 0;
  for (const key of Object.keys(WEIGHTS) as (keyof ComponentScores)[]) {
    const value = scores[key];
    if (typeof value !== "number" || !Number.isFinite(value)) continue;
    weighted += clamp(value, 0, 100) * WEIGHTS[key];
    weight += WEIGHTS[key];
  }
  if (weight === 0) return 0;
  return Math.round(weighted / weight);
}

export function sanitizePurchaseAnalysis(
  raw: unknown,
  knownIDs: Set<string>,
  similarIDs: Set<string>,
  missingFacts: string[],
): SanitizedAnalysis {
  const record = raw && typeof raw === "object" ? raw as Record<string, unknown> : {};
  const scores = componentScores(record.scores ?? record);
  const outfits = outfitsFrom(record.outfits, knownIDs, similarIDs);
  const newCombinationCount = outfits.filter((outfit) => !outfit.alreadyPossible).length;
  const recommendation = recommendationFrom(record.recommendation);
  return {
    recommendation,
    scores: { ...scores, overall: overallScore(scores) },
    summary: stripOutfitCounts(sentence(record.summary, 400) ?? "") || "The wardrobe comparison is ready.",
    reasonsToBuy: sentences(record.reasonsToBuy, 4),
    reasonsToSkip: sentences(record.reasonsToSkip ?? record.reasonsNotToBuy, 4),
    similarItemIds: ids(record.similarItemIds, similarIDs),
    compatibleItemIds: ids(record.compatibleItemIds, knownIDs).filter((id) => !similarIDs.has(id)),
    outfits,
    newCombinationCount,
    alreadyPossibleCount: outfits.length - newCombinationCount,
    gap: sentence(record.gap, 200),
    confidence: confidence(record.confidence),
    missing: unique([...missingFacts, ...sentences(record.missing, 6)]).slice(0, 6),
  };
}

function componentScores(value: unknown): ComponentScores {
  const record = value && typeof value === "object" ? value as Record<string, unknown> : {};
  const read = (key: string) => finite(record[key]);
  let scores: ComponentScores = {
    uniqueness: read("uniqueness"),
    versatility: read("versatility"),
    style: read("style"),
    gap: read("gap"),
    value: read("value"),
  };
  const present = Object.values(scores).filter((entry): entry is number => entry != null);
  if (present.length > 0 && present.every((entry) => entry <= 1)) {
    scores = {
      uniqueness: scores.uniqueness == null ? null : scores.uniqueness * 100,
      versatility: scores.versatility == null ? null : scores.versatility * 100,
      style: scores.style == null ? null : scores.style * 100,
      gap: scores.gap == null ? null : scores.gap * 100,
      value: scores.value == null ? null : scores.value * 100,
    };
  }
  return {
    uniqueness: scores.uniqueness == null ? null : clamp(scores.uniqueness, 0, 100),
    versatility: scores.versatility == null ? null : clamp(scores.versatility, 0, 100),
    style: scores.style == null ? null : clamp(scores.style, 0, 100),
    gap: scores.gap == null ? null : clamp(scores.gap, 0, 100),
    value: scores.value == null ? null : clamp(scores.value, 0, 100),
  };
}

function finite(value: unknown): number | null {
  if (value == null || value === "") return null;
  const number = typeof value === "number" ? value : Number(value);
  return Number.isFinite(number) ? number : null;
}

function outfitsFrom(value: unknown, knownIDs: Set<string>, similarIDs: Set<string>): SanitizedOutfit[] {
  if (!Array.isArray(value)) return [];
  const outfits: SanitizedOutfit[] = [];
  for (const entry of value) {
    if (outfits.length >= 3 || !entry || typeof entry !== "object") continue;
    const record = entry as Record<string, unknown>;
    const itemIds = ids(record.itemIds ?? record.pieces, knownIDs);
    if (itemIds.length === 0) continue;
    outfits.push({
      name: sentence(record.name, 80) ?? "Suggested outfit",
      itemIds,
      alreadyPossible: similarIDs.size > 0,
      note: sentence(record.note, 180) ?? "",
    });
  }
  return outfits;
}

function ids(value: unknown, allowed: Set<string>): string[] {
  const raw = Array.isArray(value) ? value : [];
  const found: string[] = [];
  for (const entry of raw) {
    const id = typeof entry === "string"
      ? entry
      : entry && typeof entry === "object" && typeof (entry as Record<string, unknown>).itemId === "string"
      ? (entry as Record<string, unknown>).itemId as string
      : "";
    if (!allowed.has(id) || found.includes(id)) continue;
    found.push(id);
  }
  return found;
}

function recommendationFrom(value: unknown): "buy" | "consider" | "skip" {
  const text = typeof value === "string" ? value.trim().toLowerCase() : "";
  if (text === "buy" || text === "consider" || text === "skip") return text;
  return "consider";
}

function confidence(value: unknown): number | null {
  if (typeof value !== "number" || !Number.isFinite(value)) return null;
  const scaled = value > 1 ? value / 100 : value;
  return Math.round(clamp(scaled, 0, 1) * 100) / 100;
}

function sentences(value: unknown, limit: number): string[] {
  const list = Array.isArray(value) ? value : [];
  return list.map((entry) => sentence(entry, 180)).filter((entry): entry is string => !!entry).slice(0, limit);
}

function sentence(value: unknown, limit: number): string | null {
  if (typeof value !== "string") return null;
  const text = value.replace(/\s+/g, " ").trim();
  if (!text || text.toLowerCase() === "null" || text.toLowerCase() === "none") return null;
  return text.slice(0, limit);
}

function stripOutfitCounts(value: string): string {
  return value.replace(/\b\d+\s+new outfits?\b/gi, "new combinations");
}

function unique(values: string[]): string[] {
  const seen = new Set<string>();
  const result: string[] = [];
  for (const value of values) {
    const key = value.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    result.push(value);
  }
  return result;
}

function clamp(value: number, low: number, high: number): number {
  return Math.min(high, Math.max(low, value));
}
