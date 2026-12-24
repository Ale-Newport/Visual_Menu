import { InvalidRequest, cacheKey, parseDish, prompt } from "./dish.js";
import { LimitReached } from "./studio.js";

const MAX_BODY = 4096;

const problem = (status, message, headers = {}) => Response.json({ error: message }, { status, headers: { "cache-control": "no-store", ...headers } });

const picture = (bytes, contentType, label, cache) =>
  new Response(bytes, { headers: { "content-type": contentType, "x-image-provider": label, "x-cache": cache, "cache-control": "private, max-age=31536000", "x-content-type-options": "nosniff" } });

// Dish names are never logged, and neither are addresses.
export async function handle(request, { images, providerName, provider, allow, draw }) {
  const { pathname } = new URL(request.url);
  if (pathname === "/health") return Response.json({ ok: true, provider: providerName });
  if (pathname !== "/v1/dish-images") return problem(404, "Not found");
  if (request.method !== "POST") return problem(405, "Use POST", { allow: "POST" });
  if (!provider) return problem(503, "No image provider is configured");
  if (!(await allow(request))) return problem(429, "Too many requests", { "retry-after": "60" });
  if (Number(request.headers.get("content-length") ?? 0) > MAX_BODY) return problem(413, "Request too large");

  let dish;
  try {
    const text = await request.text();
    if (text.length > MAX_BODY) return problem(413, "Request too large");
    dish = parseDish(JSON.parse(text));
  } catch (error) {
    return problem(400, error instanceof InvalidRequest ? error.message : "Invalid JSON");
  }

  const key = await cacheKey(dish, providerName);
  const known = await images.get(key);
  if (known) return picture(await known.arrayBuffer(), known.httpMetadata?.contentType ?? "image/jpeg", provider.label, "hit");
  try {
    const { bytes, contentType } = await draw(key, prompt(dish));
    return picture(bytes, contentType, provider.label, "miss");
  } catch (error) {
    if (error instanceof LimitReached || error?.name === "LimitReached") return problem(503, "The daily limit was reached", { "retry-after": "3600" });
    return problem(502, "The picture could not be made");
  }
}
