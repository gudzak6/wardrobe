import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { requireUser } from "../_shared/auth.ts";
import { generateContent, jsonResponse, modelName } from "../_shared/gemini.ts";

const prompt = `You are cataloging one garment from a photograph.
Return JSON only. Use null when you cannot confirm a value.
Do not invent a brand, size, fiber, or material. Brand is allowed only when a label or mark is readable.
Material is allowed only when a label states it or the construction is unmistakable, such as denim or a knit.
Name the garment plainly.

JSON keys:
name, brand, category, subcategory, primaryColor, secondaryColors, pattern, material, fit,
styleClassifications, formality, seasons, warmth, compatibleColors, stylingDescription, analysisConfidence.

category is one of Tops, Bottoms, Outerwear, Footwear, Accessories, Other.
formality is one of Casual, Smart Casual, Business Casual, Formal, or null.
seasons is an array drawn from Spring, Summer, Fall, Winter.
compatibleColors is an array of color names that work with this garment.
analysisConfidence is a number from 0 to 1.`;

Deno.serve(async (request) => {
  if (request.method !== "POST") return jsonResponse({ error: "POST required." }, 405);
  const user = await requireUser(request);
  if (user instanceof Response) return user;

  let body: { imageBase64?: string; mimeType?: string };
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Expected a JSON body." }, 400);
  }
  const image = body.imageBase64?.replace(/\s/g, "") ?? "";
  const mimeType = body.mimeType === "image/png" ? "image/png" : "image/jpeg";
  if (image.length < 100 || image.length > 8_000_000) {
    return jsonResponse({ error: "Send one clothing photograph." }, 400);
  }

  try {
    const generated = await generateContent({
      contents: [{
        role: "user",
        parts: [
          { text: prompt },
          { inline_data: { mime_type: mimeType, data: image } },
        ],
      }],
      generationConfig: { temperature: 0.2, maxOutputTokens: 450, responseMimeType: "application/json" },
    });
    const analysis = JSON.parse(generated.text.replace(/^```(?:json)?/i, "").replace(/```$/, "").trim());
    return jsonResponse({ model: modelName(), analysis });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Analysis failed.";
    return jsonResponse({ error: message }, 502);
  }
});
