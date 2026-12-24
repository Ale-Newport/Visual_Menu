# Illustration server

A small Cloudflare Worker that draws a dish when no licensed photograph exists. It is optional: without it the app hides everything about AI illustrations.

**Status:** covered by automated tests with a stand-in model. It has never been deployed or run against a real image model, so check the first pictures yourself before enabling it in a release.

## How it works

`POST /v1/dish-images` with `{ name, details, cuisine, ingredients }` returns an image. The app sends facts, never a prompt, so the endpoint is of little use as a general image generator.

| Concern | Where |
|---|---|
| Input checks, prompt, cache key | `src/dish.js` |
| Image models (add one here) | `src/providers.js` |
| One drawing per dish at a time, daily limit | `src/studio.js` (Durable Object) |
| HTTP rules | `src/handler.js` |

- The same dish is drawn once and then served to everybody from R2.
- `DAILY_LIMIT` caps new pictures per day across all users. It is the spending limit.
- `PER_ADDRESS` allows 20 requests a minute from one address.
- Dish names and addresses are not logged.

## Test

```bash
cd Backend && npm test
```

## Deploy

You need a Cloudflare account with Workers AI, R2 and Durable Objects. Drawing costs money: check the [current model price](https://developers.cloudflare.com/workers-ai/platform/pricing/) and set `DAILY_LIMIT` to match your budget first.

```bash
cd Backend && npx wrangler login
```

```bash
cd Backend && npx wrangler r2 bucket create visual-menu-dish-images
```

```bash
cd Backend && npx wrangler deploy
```

Then put the host it prints, without `https://`, in `Config/Local.xcconfig` as `IMAGE_API_HOST` and rebuild the app.

### Using OpenAI instead

Set `IMAGE_PROVIDER` to `openai-images` and add `OPENAI_IMAGE_MODEL` to `vars` in `wrangler.jsonc`. The key is a secret and never goes in a file:

```bash
cd Backend && npx wrangler secret put OPENAI_API_KEY
```

## Before a wide release

Requests are limited by address and by day, but the server cannot yet tell the real app from a copycat. Add [App Attest](https://developer.apple.com/documentation/devicecheck/establishing-your-app-s-integrity) if the address becomes a target.
