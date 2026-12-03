const MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";
const DEADLINE_MS = 8000;

export type GeminiResult = {
  text: string;
  model: string;
  durationMs: number;
  inputTokens: number | null;
  outputTokens: number | null;
  retries: number;
};

export function modelName(): string {
  return MODEL;
}

/** Flash-Lite uses a thinking level. Gemini 3.8 Flash rejects that field and accepts a token budget instead. */
function thinkingConfig(): Record<string, unknown> | null {
  if (MODEL.includes("lite")) return { thinkingLevel: "minimal" };
  if (MODEL.includes("3.8")) return { thinkingBudget: 0 };
  return null;
}

function withLimits(body: unknown): unknown {
  if (!body || typeof body !== "object") return body;
  const copy = { ...(body as Record<string, unknown>) };
  const config = { ...((copy.generationConfig as Record<string, unknown> | undefined) ?? {}) };
  const thinking = thinkingConfig();
  if (thinking) config.thinkingConfig = thinking;
  if (config.maxOutputTokens == null) config.maxOutputTokens = 900;
  copy.generationConfig = config;
  return copy;
}

export async function generateContent(body: unknown, deadlineMs = DEADLINE_MS): Promise<GeminiResult> {
  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) throw new Error("GEMINI_API_KEY is not set on the server.");

  const started = performance.now();
  const deadline = started + deadlineMs;
  let lastError = "Gemini request failed.";
  let retries = 0;

  for (let attempt = 0; attempt < 2; attempt++) {
    const remaining = Math.max(1_000, deadline - performance.now());
    let response: Response;
    try {
      response = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${MODEL}:generateContent`,
        {
          method: "POST",
          headers: { "content-type": "application/json", "x-goog-api-key": key },
          body: JSON.stringify(withLimits(body)),
          signal: AbortSignal.timeout(remaining),
        },
      );
    } catch (error) {
      const name = error instanceof Error ? error.name : "";
      if (name === "TimeoutError" || name === "AbortError") throw new Error("The clothing read timed out.");
      throw error;
    }
    if (response.ok) {
      const parsed = await response.json();
      const text = responseText(parsed);
      if (text.length === 0) throw new Error("Gemini returned no text.");
      const usage = parsed?.usageMetadata ?? {};
      return {
        text,
        model: MODEL,
        durationMs: Math.round(performance.now() - started),
        inputTokens: typeof usage.promptTokenCount === "number" ? usage.promptTokenCount : null,
        outputTokens: typeof usage.candidatesTokenCount === "number" ? usage.candidatesTokenCount : null,
        retries,
      };
    }

    const detail = (await response.text()).slice(0, 300);
    lastError = `Gemini HTTP ${response.status}: ${detail}`;
    const retryable = response.status === 429 || response.status >= 500;
    const timeLeft = deadline - performance.now();
    if (!retryable || attempt === 1 || timeLeft < 700) break;
    const retryAfter = Number(response.headers.get("retry-after"));
    const asked = Number.isFinite(retryAfter) && retryAfter > 0 ? retryAfter * 1000 : 600;
    if (asked > timeLeft - 400) break;
    retries += 1;
    await new Promise((resolve) => setTimeout(resolve, asked));
  }
  throw new Error(lastError);
}

/** Flash models put reasoning in a thought part. The outfit JSON is the remaining text. */
function responseText(parsed: { candidates?: Array<{ content?: { parts?: Array<{ text?: string; thought?: boolean }> } }> }): string {
  const parts = parsed?.candidates?.[0]?.content?.parts ?? [];
  return parts
    .filter((part) => part?.thought !== true && typeof part?.text === "string")
    .map((part) => part.text as string)
    .join("")
    .trim();
}

export function estimatedCostUsd(inputTokens: number | null, outputTokens: number | null): number | null {
  if (inputTokens == null && outputTokens == null) return null;
  const inputRate = Number(Deno.env.get("GEMINI_INPUT_USD_PER_MILLION") ?? "0.30");
  const outputRate = Number(Deno.env.get("GEMINI_OUTPUT_USD_PER_MILLION") ?? "2.50");
  const input = ((inputTokens ?? 0) * (Number.isFinite(inputRate) ? inputRate : 0.30)) / 1_000_000;
  const output = ((outputTokens ?? 0) * (Number.isFinite(outputRate) ? outputRate : 2.50)) / 1_000_000;
  return Math.round((input + output) * 1_000_000) / 1_000_000;
}

export function logDaily(fields: Record<string, unknown>) {
  console.log(JSON.stringify({ event: "daily-edit", at: new Date().toISOString(), ...fields }));
}

export function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { "content-type": "application/json" },
  });
}
