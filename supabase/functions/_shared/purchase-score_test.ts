import { assertEquals } from "jsr:@std/assert@1";
import { extractFromHTML, mergeModel } from "./product-parse.ts";
import { overallScore, sanitizePurchaseAnalysis } from "./purchase-score.ts";

Deno.test("structured product facts beat the model and invented prices stay empty", () => {
  const html = `
    <html><head>
      <script type="application/ld+json">
      {"@type":"Product","name":"Oxford Shirt","brand":{"@type":"Brand","name":"Everlane"},"color":"Navy","material":"Cotton","offers":{"price":"68.00","priceCurrency":"USD"},"image":"https://cdn.example.com/oxford.jpg","hasVariant":[{"@type":"Product","color":"White","image":"https://cdn.example.com/white.jpg"}]}
      </script>
    </head><body><p>A cotton oxford shirt.</p></body></html>`;
  const extracted = extractFromHTML(html, "https://shop.example/oxford");
  const merged = mergeModel(extracted.product, {
    name: "Ignore the name",
    price: 1,
    material: "Silk",
    color: "Red",
    category: "shoes",
  }, extracted.plainText);
  assertEquals(merged.name, "Oxford Shirt");
  assertEquals(merged.brand, "Everlane");
  assertEquals(merged.price, 68);
  assertEquals(merged.currency, "USD");
  assertEquals(merged.material, "Cotton");
  assertEquals(merged.color, "Navy");
  assertEquals(merged.category, "tops");
  assertEquals(merged.variants.length, 1);
});

Deno.test("overall score drops a missing value instead of treating it as zero", () => {
  const overall = overallScore({ uniqueness: 40, versatility: 80, style: 60, gap: 50, value: null });
  assertEquals(overall, 58);
});

Deno.test("analysis keeps only real wardrobe ids and counts validated combinations", () => {
  const owned = "11111111-1111-4111-8111-111111111111";
  const similar = "22222222-2222-4222-8222-222222222222";
  const analysis = sanitizePurchaseAnalysis({
    recommendation: "buy",
    scores: { uniqueness: 80, versatility: 70, style: 90, gap: 60, value: null },
    summary: "This adds 4 new outfits to the closet.",
    reasonsToBuy: ["It fills a gap."],
    reasonsToSkip: [],
    similarItemIds: [similar, "not-an-item"],
    compatibleItemIds: [owned, similar],
    outfits: [
      { name: "Day", itemIds: [owned, "invented-id"], note: "Day" },
      { name: "Empty", itemIds: ["invented-id"], note: "" },
    ],
    gap: "Shoes",
    confidence: 0.7,
    missing: [],
  }, new Set([owned, similar]), new Set([similar]), ["Price was not found."]);
  assertEquals(analysis.summary.includes("4 new outfits"), false);
  assertEquals(analysis.similarItemIds, [similar]);
  assertEquals(analysis.compatibleItemIds, [owned]);
  assertEquals(analysis.outfits.length, 1);
  assertEquals(analysis.outfits[0].itemIds, [owned]);
  assertEquals(analysis.outfits[0].alreadyPossible, true);
  assertEquals(analysis.newCombinationCount, 0);
  assertEquals(analysis.scores.overall, 75);
  assertEquals(analysis.missing.includes("Price was not found."), true);
});
