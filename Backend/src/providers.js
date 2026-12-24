// Each provider turns a prompt into { bytes, contentType }. Choose one with the IMAGE_PROVIDER variable.

export const providers = {
  // Runs inside Cloudflare: no API key exists anywhere.
  "workers-ai-flux": {
    label: "FLUX.2 [klein]",
    async generate(prompt, env) {
      const form = new FormData();
      form.append("prompt", prompt);
      form.append("width", "1024");
      form.append("height", "768");
      const request = new Response(form);
      const result = await env.AI.run("@cf/black-forest-labs/flux-2-klein-4b", {
        multipart: { body: request.body, contentType: request.headers.get("content-type") },
      });
      if (typeof result?.image !== "string") throw new Error("The model returned no image");
      return { bytes: Uint8Array.from(atob(result.image), (c) => c.charCodeAt(0)) };
    },
  },

  // Needs `npx wrangler secret put OPENAI_API_KEY`.
  "openai-images": {
    label: "OpenAI",
    async generate(prompt, env, signal) {
      if (!env.OPENAI_API_KEY || !env.OPENAI_IMAGE_MODEL) throw new Error("OPENAI_API_KEY and OPENAI_IMAGE_MODEL are not set");
      const response = await fetch("https://api.openai.com/v1/images/generations", {
        method: "POST",
        signal,
        headers: { authorization: `Bearer ${env.OPENAI_API_KEY}`, "content-type": "application/json" },
        body: JSON.stringify({ model: env.OPENAI_IMAGE_MODEL, prompt, size: "1536x1024", output_format: "jpeg" }),
      });
      if (!response.ok) throw new Error(`Provider answered ${response.status}`);
      const result = await response.json();
      const image = result?.data?.[0]?.b64_json;
      if (typeof image !== "string") throw new Error("The model returned no image");
      return { bytes: Uint8Array.from(atob(image), (c) => c.charCodeAt(0)) };
    },
  },
};

// Trusts the bytes, not what a provider claims about them.
export function imageType(bytes) {
  const starts = (...values) => values.every((value, index) => bytes[index] === value);
  if (starts(0xff, 0xd8, 0xff)) return "image/jpeg";
  if (starts(0x89, 0x50, 0x4e, 0x47)) return "image/png";
  if (starts(0x52, 0x49, 0x46, 0x46) && bytes[8] === 0x57 && bytes[9] === 0x45) return "image/webp";
  return null;
}
