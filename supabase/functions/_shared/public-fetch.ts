const MAX_HTML = 800_000;
const MAX_IMAGE = 1_500_000;
const BUDGET_MS = 12_000;
const HOP_LIMIT = 5;

export async function fetchPublic(raw: string, kind: "page" | "image", started: number): Promise<Record<string, string>> {
  const checked = await publicURL(raw);
  if (typeof checked === "string") return { outcome: "rejected", reason: checked };

  let current = checked;
  for (let hop = 0; hop < HOP_LIMIT; hop++) {
    const remaining = BUDGET_MS - (Date.now() - started);
    if (remaining < 400) {
      return { outcome: "unavailable", reason: "Automatic import isn't available for this retailer." };
    }
    const destination = await publicURL(current.toString());
    if (typeof destination === "string") {
      return { outcome: "unavailable", reason: "That link points at a private network." };
    }
    current = destination;

    let response: Response;
    try {
      response = await fetch(current, {
        redirect: "manual",
        signal: AbortSignal.timeout(Math.min(8_000, remaining)),
        headers: {
          accept: kind === "image" ? "image/jpeg,image/png,image/webp,image/gif" : "text/html,application/xhtml+xml",
          "user-agent": "Rotation/1.0 (product import)",
        },
      });
    } catch (error) {
      const name = error instanceof Error ? error.name : "";
      if (name === "TimeoutError" || name === "AbortError") {
        return { outcome: "unavailable", reason: "Automatic import isn't available for this retailer." };
      }
      return { outcome: "rejected", reason: "This link could not be opened." };
    }

    if ([301, 302, 303, 307, 308].includes(response.status)) {
      const location = response.headers.get("location");
      await response.body?.cancel();
      if (!location) return { outcome: "unavailable", reason: "Automatic import isn't available for this retailer." };
      current = new URL(location, current);
      continue;
    }

    if (response.status === 401 || response.status === 403 || response.status === 429 || response.status >= 500) {
      await response.body?.cancel();
      return { outcome: "unavailable", reason: "Automatic import isn't available for this retailer." };
    }
    if (response.status !== 200) {
      await response.body?.cancel();
      return { outcome: "unavailable", reason: "Automatic import isn't available for this retailer." };
    }

    const limit = kind === "image" ? MAX_IMAGE : MAX_HTML;
    const read = await readLimited(response, limit);
    if (kind === "image") {
      if (read.truncated || read.bytes.byteLength < 32) {
        return { outcome: "unavailable", reason: "The product image could not be downloaded." };
      }
      const mime = imageMime(read.bytes);
      if (!mime) return { outcome: "unavailable", reason: "The product image could not be downloaded." };
      return { outcome: "image", mimeType: mime, imageBase64: encodeBase64(read.bytes) };
    }

    const type = (response.headers.get("content-type") ?? "").toLowerCase();
    const htmlType = type.includes("text/html") || type.includes("application/xhtml") || type === "";
    if (!htmlType || !looksLikeHTML(read.bytes)) {
      return { outcome: "unavailable", reason: "Automatic import isn't available for this page." };
    }
    const html = new TextDecoder("utf-8", { fatal: false }).decode(read.bytes);
    return { outcome: "html", finalURL: current.toString(), html };
  }
  return { outcome: "unavailable", reason: "Automatic import isn't available for this retailer." };
}

export function canonicalKey(raw: string): string | null {
  try {
    const url = new URL(raw);
    url.hash = "";
    url.hostname = url.hostname.toLowerCase().replace(/\.$/, "");
    if (url.pathname.length > 1 && url.pathname.endsWith("/")) url.pathname = url.pathname.slice(0, -1);
    return url.toString();
  } catch {
    return null;
  }
}

export function syntaxPublicURL(raw: string): URL | null {
  try {
    const url = new URL(raw);
    if (url.username || url.password) return null;
    if (url.protocol !== "http:" && url.protocol !== "https:") return null;
    if (url.port !== "" && url.port !== "80" && url.port !== "443") return null;
    const host = url.hostname.toLowerCase().replace(/\.$/, "");
    if (!host || isBlockedName(host) || isBlockedAddress(host)) return null;
    if (url.pathname.toLowerCase().endsWith(".svg")) return null;
    return url;
  } catch {
    return null;
  }
}

async function publicURL(raw: string): Promise<URL | string> {
  const trimmed = raw.trim();
  if (!trimmed || trimmed.length > 2048) return "Enter a product page link.";
  let url: URL;
  try {
    url = new URL(trimmed);
  } catch {
    return "Enter a product page link.";
  }
  if (url.username || url.password) return "Enter a product page link.";
  if (url.protocol !== "http:" && url.protocol !== "https:") return "Use an http or https link.";
  if (url.port !== "" && url.port !== "80" && url.port !== "443") return "Use an http or https link.";
  const host = url.hostname.toLowerCase().replace(/\.$/, "");
  if (!host || isBlockedName(host) || isBlockedAddress(host)) return "That link points at a private network.";
  if (!isAddress(host)) {
    const ips = await addresses(host);
    if (ips.some((ip) => isBlockedAddress(ip))) return "That link points at a private network.";
  }
  return url;
}

function isBlockedName(host: string): boolean {
  if (/^\d+$/.test(host)) return true;
  if (host === "localhost" || host === "localhost.localdomain" || host === "metadata.google.internal") return true;
  return [".local", ".localhost", ".localdomain", ".internal", ".home.arpa"].some((suffix) =>
    host.endsWith(suffix) || host === suffix.slice(1)
  );
}

function isAddress(host: string): boolean {
  return host.includes(":") || /^[\d.]+$/.test(host);
}

function isBlockedAddress(host: string): boolean {
  const value = host.toLowerCase().replace(/^\[|\]$/g, "");
  if (value.includes(":")) return isPrivateIPv6(value);
  if (/^[\d.]+$/.test(value)) return !isIPv4(value) || isPrivateIPv4(value);
  return false;
}

function isIPv4(host: string): boolean {
  const parts = host.split(".");
  if (parts.length !== 4) return false;
  return parts.every((part) => /^\d{1,3}$/.test(part) && Number(part) <= 255);
}

function isPrivateIPv4(host: string): boolean {
  if (!isIPv4(host)) return true;
  const [a, b, c] = host.split(".").map(Number);
  if (a === 0 || a === 10 || a === 127) return true;
  if (a === 169 && b === 254) return true;
  if (a === 172 && b >= 16 && b <= 31) return true;
  if (a === 192 && b === 168) return true;
  if (a === 100 && b >= 64 && b <= 127) return true;
  if (a === 192 && b === 0 && (c === 0 || c === 2)) return true;
  if (a === 198 && (b === 18 || b === 19)) return true;
  if (a === 198 && b === 51 && c === 100) return true;
  if (a === 203 && b === 0 && c === 113) return true;
  if (a >= 224) return true;
  return false;
}

function isPrivateIPv6(host: string): boolean {
  if (host === "::1" || host === "::") return true;
  const head = host.split(":")[0] ?? "";
  if (head.startsWith("fc") || head.startsWith("fd") || head.startsWith("ff")) return true;
  if (/^fe[89ab]/.test(head)) return true;
  const mapped = host.match(/:ffff:(\d+\.\d+\.\d+\.\d+)$/);
  if (mapped) return isPrivateIPv4(mapped[1]);
  return false;
}

async function addresses(host: string): Promise<string[]> {
  const lookups = [
    Deno.resolveDns(host, "A").catch(() => [] as string[]),
    Deno.resolveDns(host, "AAAA").catch(() => [] as string[]),
  ];
  const results = await Promise.all(lookups);
  return results.flat();
}

async function readLimited(response: Response, max: number): Promise<{ bytes: Uint8Array; truncated: boolean }> {
  const reader = response.body?.getReader();
  if (!reader) return { bytes: new Uint8Array(), truncated: false };
  const chunks: Uint8Array[] = [];
  let total = 0;
  let truncated = false;
  while (total < max) {
    const { done, value } = await reader.read();
    if (done || !value) break;
    const room = max - total;
    if (value.byteLength > room) {
      chunks.push(value.subarray(0, room));
      total += room;
      truncated = true;
      break;
    }
    chunks.push(value);
    total += value.byteLength;
  }
  await reader.cancel();
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return { bytes, truncated };
}

function looksLikeHTML(bytes: Uint8Array): boolean {
  const head = new TextDecoder().decode(bytes.subarray(0, 240)).replace(/^\uFEFF/, "").trimStart().toLowerCase();
  return head.startsWith("<!doctype html") || head.startsWith("<html") || head.startsWith("<head") || head.includes("<html");
}

function imageMime(bytes: Uint8Array): string | null {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return "image/jpeg";
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47) return "image/png";
  if (bytes.length >= 6 && bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46) return "image/gif";
  if (
    bytes.length >= 12 &&
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50
  ) return "image/webp";
  return null;
}

function encodeBase64(bytes: Uint8Array): string {
  let binary = "";
  const size = 0x8000;
  for (let index = 0; index < bytes.length; index += size) {
    binary += String.fromCharCode(...bytes.subarray(index, index + size));
  }
  return btoa(binary);
}
