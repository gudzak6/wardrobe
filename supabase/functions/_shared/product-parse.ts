import { syntaxPublicURL } from "./public-fetch.ts";

export type ProductVariant = {
  color: string | null;
  name: string | null;
  imageURL: string | null;
};

export type ExtractedProduct = {
  name: string | null;
  brand: string | null;
  price: number | null;
  currency: string | null;
  imageURL: string | null;
  description: string | null;
  category: string | null;
  subcategory: string | null;
  color: string | null;
  material: string | null;
  fit: string | null;
  silhouette: string | null;
  styleTags: string[];
  formality: string | null;
  productURL: string;
  variants: ProductVariant[];
};

const GARMENTS: { pattern: RegExp; category: string; subcategory: string }[] = [
  { pattern: /t-?\s*shirts?|\btees?\b/i, category: "tops", subcategory: "t-shirt" },
  { pattern: /polos?\b/i, category: "tops", subcategory: "polo" },
  { pattern: /sweatshirts?|hoodies?/i, category: "tops", subcategory: "sweatshirt" },
  { pattern: /sweaters?|cardigans?/i, category: "tops", subcategory: "sweater" },
  { pattern: /henleys?/i, category: "tops", subcategory: "henley" },
  { pattern: /button[-\s]?downs?|oxfords?/i, category: "tops", subcategory: "button-down" },
  { pattern: /jeans?/i, category: "bottoms", subcategory: "jeans" },
  { pattern: /chinos?/i, category: "bottoms", subcategory: "chinos" },
  { pattern: /trousers?|\bpants?\b|shorts?/i, category: "bottoms", subcategory: "trousers" },
  { pattern: /blazers?/i, category: "outerwear", subcategory: "blazer" },
  { pattern: /coats?/i, category: "outerwear", subcategory: "coat" },
  { pattern: /jackets?|overshirts?/i, category: "outerwear", subcategory: "jacket" },
  { pattern: /sneakers?/i, category: "shoes", subcategory: "sneakers" },
  { pattern: /loafers?/i, category: "shoes", subcategory: "loafers" },
  { pattern: /boots?/i, category: "shoes", subcategory: "boots" },
  { pattern: /\bshirts?\b/i, category: "tops", subcategory: "button-down" },
];

export function emptyProduct(url: string): ExtractedProduct {
  return {
    name: null,
    brand: null,
    price: null,
    currency: null,
    imageURL: null,
    description: null,
    category: null,
    subcategory: null,
    color: null,
    material: null,
    fit: null,
    silhouette: null,
    styleTags: [],
    formality: null,
    productURL: url,
    variants: [],
  };
}

export function extractFromHTML(html: string, pageURL: string): { product: ExtractedProduct; plainText: string } {
  const product = emptyProduct(pageURL);
  const nodes = jsonLD(html);
  const byID = new Map<string, Record<string, unknown>>();
  for (const node of nodes) {
    if (typeof node["@id"] === "string") byID.set(node["@id"], node);
  }
  for (const node of nodes) {
    if (!isProduct(types(node))) continue;
    fillProduct(node, product, byID, pageURL);
    for (const variant of variantsOf(node)) fillVariant(variant, product, pageURL);
  }
  fillOpenGraph(html, product, pageURL);
  fillItemProps(html, product, pageURL);
  const signals = product.brand || product.price != null || product.description || product.imageURL || product.variants.length > 0;
  if (!product.name && signals) product.name = pageTitle(html);
  classifyProduct(product);
  const plainText = visibleText(html);
  return { product, plainText };
}

export function needsModel(product: ExtractedProduct, plainText: string): boolean {
  if (plainText.trim().length < 120) return false;
  return !product.category || !product.color || !product.material || !product.fit || !product.name;
}

/** Fills only empty fields. String facts must appear in the page text. Price is never taken from the model. */
export function mergeModel(product: ExtractedProduct, model: Record<string, unknown>, pageText: string): ExtractedProduct {
  const next = { ...product, styleTags: [...product.styleTags], variants: product.variants };
  const stated = (value: unknown): string | null => {
    const text = clean(value, 80);
    if (!text || !pageText.toLowerCase().includes(text.toLowerCase())) return null;
    return text;
  };
  if (!next.name) next.name = stated(model.name);
  if (!next.brand) next.brand = stated(model.brand);
  if (!next.color) next.color = stated(model.color);
  if (!next.material) next.material = stated(model.material);
  if (!next.fit) next.fit = stated(model.fit);
  if (!next.silhouette) next.silhouette = stated(model.silhouette);
  if (!next.description) {
    const description = stated(model.description);
    if (description && description !== next.name) next.description = description.slice(0, 500);
  }
  if (!next.category) {
    const classified = classify(`${text(model.category) ?? ""} ${text(model.subcategory) ?? ""} ${text(model.name) ?? ""}`);
    const keyword = classified?.subcategory.replace("-", " ");
    const haystack = pageText.toLowerCase();
    if (classified && keyword && (haystack.includes(keyword) || haystack.includes(classified.subcategory))) {
      next.category = classified.category;
      next.subcategory = classified.subcategory;
    }
  }
  if (next.styleTags.length === 0 && Array.isArray(model.styleTags)) {
    next.styleTags = model.styleTags
      .map((tag) => stated(tag))
      .filter((tag): tag is string => !!tag)
      .slice(0, 6);
  }
  if (!next.formality) {
    const formality = stated(model.formality)?.toLowerCase();
    if (formality === "casual") next.formality = "casual";
    if (formality === "smart casual" || formality === "smartcasual") next.formality = "smartCasual";
    if (formality === "office" || formality === "business casual") next.formality = "office";
    if (formality === "elevated") next.formality = "elevated";
    if (formality === "formal") next.formality = "formal";
  }
  if (!next.imageURL && next.variants[0]?.imageURL) next.imageURL = next.variants[0].imageURL;
  return next;
}

function fillProduct(
  node: Record<string, unknown>,
  product: ExtractedProduct,
  ids: Map<string, Record<string, unknown>>,
  pageURL: string,
) {
  product.name ??= clip(text(node.name), 140);
  product.brand ??= clip(brandName(node.brand, ids), 80);
  product.color ??= clip(text(node.color), 40);
  const description = clip(text(node.description), 500);
  if (!product.description && description && description !== product.name) product.description = description;
  product.price ??= priceOf(node.offers);
  product.currency ??= currencyOf(node.offers);
  product.material ??= clip(text(node.material), 80);
  readProperties(node.additionalProperty, product);
  const image = firstImage(node.image, pageURL);
  if (!product.imageURL && image) product.imageURL = image;
  const classified = classify(`${text(node.category) ?? ""} ${text(node.name) ?? ""}`);
  if (!product.category && classified) {
    product.category = classified.category;
    product.subcategory = classified.subcategory;
  }
}

function fillVariant(node: Record<string, unknown>, product: ExtractedProduct, pageURL: string) {
  if (product.variants.length >= 8) return;
  const color = clip(text(node.color), 40);
  const name = clip(text(node.name), 140);
  const imageURL = firstImage(node.image, pageURL);
  if (!color && !imageURL) return;
  const exists = product.variants.some((variant) => variant.color === color && variant.imageURL === imageURL);
  if (exists) return;
  product.variants.push({ color, name, imageURL });
  product.color ??= color;
  product.imageURL ??= imageURL;
}

function fillOpenGraph(html: string, product: ExtractedProduct, pageURL: string) {
  const meta = metaTags(html);
  const first = (key: string): string | null =>
    meta.get(key)?.map((value) => clip(plain(value), 500)).find((value): value is string => !!value) ?? null;
  const site = first("og:site_name");
  if (!product.name) product.name = clip(stripSite(first("og:title") ?? "", site), 140);
  product.brand ??= clip(first("product:brand"), 80);
  product.color ??= clip(first("product:color"), 40);
  if (!product.description) {
    const description = first("og:description") ?? first("description");
    if (description && description !== product.name) product.description = clip(description, 500);
  }
  if (product.price == null) product.price = decimal(first("product:price:amount") ?? "");
  product.currency ??= clip(first("product:price:currency"), 8);
  if (!product.imageURL) {
    for (const key of ["og:image:secure_url", "og:image", "og:image:url", "twitter:image"]) {
      const image = firstImage(first(key), pageURL);
      if (image) {
        product.imageURL = image;
        break;
      }
    }
  }
}

function fillItemProps(html: string, product: ExtractedProduct, pageURL: string) {
  const pattern = /itemprop\s*=\s*["']([^"']+)["'][^>]*(?:content\s*=\s*["']([^"']*)["'][^>]*)?(?:>([^<]*))?/gi;
  for (const match of html.matchAll(pattern)) {
    const key = match[1].toLowerCase();
    const value = clip(plain(match[2] || match[3] || ""), 500);
    if (!value) continue;
    if (key === "name") product.name ??= clip(value, 140);
    if (key === "brand") product.brand ??= clip(value, 80);
    if (key === "color") product.color ??= clip(value, 40);
    if (key === "description" && value !== product.name) product.description ??= clip(value, 500);
    if (key === "material") product.material ??= clip(value, 80);
    if (key === "price" && product.price == null) product.price = decimal(value);
    if (key === "pricecurrency") product.currency ??= clip(value, 8);
    if (key === "image" && !product.imageURL) product.imageURL = firstImage(value, pageURL);
  }
}

function classifyProduct(product: ExtractedProduct) {
  if (product.category) return;
  const classified = classify(product.name ?? "");
  if (!classified) return;
  product.category = classified.category;
  product.subcategory = classified.subcategory;
}

function classify(value: string): { category: string; subcategory: string } | null {
  for (const garment of GARMENTS) {
    if (garment.pattern.test(value)) return { category: garment.category, subcategory: garment.subcategory };
  }
  return null;
}

function readProperties(value: unknown, product: ExtractedProduct) {
  const list = Array.isArray(value) ? value : value ? [value] : [];
  for (const entry of list) {
    if (!entry || typeof entry !== "object") continue;
    const record = entry as Record<string, unknown>;
    const name = (text(record.name) ?? "").toLowerCase();
    const property = clip(text(record.value), 80);
    if (!property) continue;
    if (!product.material && /material|fabric|fiber/.test(name)) product.material = property;
    if (!product.fit && name === "fit") product.fit = property;
    if (!product.silhouette && /silhouette|cut/.test(name)) product.silhouette = property;
  }
}

function jsonLD(html: string): Record<string, unknown>[] {
  const pattern = /<script\b[^>]*type\s*=\s*["']application\/ld\+json[^"']*["'][^>]*>([\s\S]*?)<\/script>/gi;
  const nodes: Record<string, unknown>[] = [];
  for (const match of html.matchAll(pattern)) {
    let body = match[1].trim();
    if (body.startsWith("<!--")) body = body.slice(4).trim();
    if (body.endsWith("-->")) body = body.slice(0, -3).trim();
    try {
      walk(JSON.parse(body), nodes);
    } catch {
      continue;
    }
  }
  return nodes;
}

function walk(value: unknown, nodes: Record<string, unknown>[]) {
  if (Array.isArray(value)) {
    value.forEach((entry) => walk(entry, nodes));
    return;
  }
  if (!value || typeof value !== "object") return;
  const record = value as Record<string, unknown>;
  if (record["@type"] || record["@id"]) nodes.push(record);
  Object.values(record).forEach((entry) => walk(entry, nodes));
}

function types(node: Record<string, unknown>): string[] {
  const value = node["@type"];
  if (typeof value === "string") return [value];
  if (Array.isArray(value)) return value.filter((entry): entry is string => typeof entry === "string");
  return [];
}

function isProduct(values: string[]): boolean {
  return values.some((value) => {
    const name = value.split("/").pop()?.toLowerCase() ?? value.toLowerCase();
    return name === "product" || name === "productgroup" || name === "individualproduct";
  });
}

function variantsOf(node: Record<string, unknown>): Record<string, unknown>[] {
  const value = node.hasVariant ?? node.model;
  const list = Array.isArray(value) ? value : value ? [value] : [];
  return list.filter((entry): entry is Record<string, unknown> => !!entry && typeof entry === "object");
}

function brandName(value: unknown, ids: Map<string, Record<string, unknown>>): string | null {
  if (typeof value === "string") {
    if (value.startsWith("http") || value.startsWith("#") || value.startsWith("/")) {
      return text(ids.get(value)?.name);
    }
    return text(value);
  }
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return text(record.name) ?? (typeof record["@id"] === "string" ? text(ids.get(record["@id"])?.name) : null);
  }
  return null;
}

function firstImage(value: unknown, pageURL: string): string | null {
  const candidates = imageValues(value);
  for (const candidate of candidates) {
    const resolved = resolve(candidate, pageURL);
    if (resolved) return resolved;
  }
  return null;
}

function imageValues(value: unknown): string[] {
  if (typeof value === "string") return [value];
  if (Array.isArray(value)) return value.flatMap(imageValues);
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    const url = record.url ?? record.contentUrl;
    return typeof url === "string" ? [url] : [];
  }
  return [];
}

function resolve(raw: string, pageURL: string): string | null {
  const value = plain(raw).trim();
  if (!value || value.startsWith("data:")) return null;
  try {
    const absolute = new URL(value.startsWith("//") ? `https:${value}` : value, pageURL);
    return syntaxPublicURL(absolute.toString())?.toString() ?? null;
  } catch {
    return null;
  }
}

function metaTags(html: string): Map<string, string[]> {
  const tags = new Map<string, string[]>();
  const pattern = /<meta\b[^>]*>/gi;
  for (const match of html.matchAll(pattern)) {
    const tag = match[0];
    const key = attribute(tag, "property") ?? attribute(tag, "name");
    const content = attribute(tag, "content");
    if (!key || !content) continue;
    const list = tags.get(key.toLowerCase()) ?? [];
    list.push(content);
    tags.set(key.toLowerCase(), list);
  }
  return tags;
}

function attribute(tag: string, name: string): string | null {
  const match = tag.match(new RegExp(`${name}\\s*=\\s*["']([^"']*)["']`, "i"));
  return match ? match[1] : null;
}

function pageTitle(html: string): string | null {
  const match = html.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
  if (!match) return null;
  const site = metaTags(html).get("og:site_name")?.[0];
  return clip(stripSite(plain(match[1]), site ? plain(site) : null), 140);
}

function visibleText(html: string): string {
  const withoutCode = html
    .replace(/<script[\s\S]*?<\/script>/gi, " ")
    .replace(/<style[\s\S]*?<\/style>/gi, " ")
    .replace(/<noscript[\s\S]*?<\/noscript>/gi, " ");
  return plain(withoutCode.replace(/<[^>]+>/g, " ")).replace(/\s+/g, " ").trim().slice(0, 6000);
}

function priceOf(value: unknown): number | null {
  if (Array.isArray(value)) {
    for (const entry of value) {
      const price = priceOf(entry);
      if (price != null) return price;
    }
    return null;
  }
  if (value && typeof value === "object") {
    const record = value as Record<string, unknown>;
    return decimal(text(record.price) ?? text(record.lowPrice) ?? "");
  }
  return decimal(text(value) ?? "");
}

function currencyOf(value: unknown): string | null {
  if (Array.isArray(value)) {
    for (const entry of value) {
      const currency = currencyOf(entry);
      if (currency) return currency;
    }
    return null;
  }
  if (value && typeof value === "object") return clip(text((value as Record<string, unknown>).priceCurrency), 8);
  return null;
}

export function decimal(raw: string): number | null {
  let value = raw.replace(/[^0-9.,]/g, "");
  if (!value) return null;
  const dot = value.lastIndexOf(".");
  const comma = value.lastIndexOf(",");
  if (dot >= 0 && comma >= 0) {
    value = dot > comma ? value.replace(/,/g, "") : value.replace(/\./g, "").replace(",", ".");
  } else if (comma >= 0) {
    const parts = value.split(",");
    value = parts.length === 2 && parts[1].length === 2 ? value.replace(",", ".") : value.replace(/,/g, "");
  }
  const amount = Number(value);
  if (!Number.isFinite(amount) || amount < 0 || amount >= 100_000) return null;
  return amount;
}

function text(value: unknown): string | null {
  if (typeof value === "string") return value;
  if (typeof value === "number" && Number.isFinite(value)) return String(value);
  return null;
}

function clean(value: unknown, limit: number): string | null {
  const raw = text(value)?.trim() ?? "";
  if (!raw || raw.toLowerCase() === "null" || raw.toLowerCase() === "unknown") return null;
  return clip(raw, limit);
}

function clip(value: string | null, limit: number): string | null {
  const trimmed = value?.replace(/\s+/g, " ").trim() ?? "";
  if (!trimmed) return null;
  return trimmed.slice(0, limit);
}

function plain(value: string): string {
  return value
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, "\"")
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&#(\d+);/g, (_, code) => String.fromCharCode(Number(code)));
}

function stripSite(title: string, site: string | null): string {
  let value = title.trim();
  if (!site) return value;
  const escaped = site.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  value = value.replace(new RegExp(`\\s*[|\\-–—]\\s*${escaped}\\s*$`, "i"), "").trim();
  if (value.toLowerCase() === site.toLowerCase()) return "";
  return value;
}
