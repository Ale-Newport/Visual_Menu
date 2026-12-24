import { imageType } from "./providers.js";

export class LimitReached extends Error {
  name = "LimitReached";
}

// Draws pictures one time each. A single instance serves everyone, so equal requests that arrive together share one
// generation and the daily limit is exact.
export class StudioCore {
  #running = new Map();

  constructor({ storage, images, provider, providerName, env, dailyLimit, timeout = 45_000, attempts = 2, now = () => Date.now() }) {
    Object.assign(this, { storage, images, provider, providerName, env, dailyLimit, timeout, attempts, now });
  }

  picture(key, prompt) {
    const running = this.#running.get(key);
    if (running) return running;
    const work = this.#draw(key, prompt).finally(() => this.#running.delete(key));
    this.#running.set(key, work);
    return work;
  }

  async #draw(key, prompt) {
    const known = await this.images.get(key);
    if (known) return { bytes: new Uint8Array(await known.arrayBuffer()), contentType: known.httpMetadata?.contentType ?? "image/jpeg" };

    const day = `count:${new Date(this.now()).toISOString().slice(0, 10)}`;
    let lastError;
    for (let attempt = 0; attempt < this.attempts; attempt += 1) {
      // Counted before the call: a failed generation may be billed too.
      const used = (await this.storage.get(day)) ?? 0;
      if (used >= this.dailyLimit) throw new LimitReached();
      await this.storage.put(day, used + 1);
      try {
        const started = this.now();
        const signal = AbortSignal.timeout(this.timeout);
        const { bytes } = await Promise.race([
          this.provider.generate(prompt, this.env, signal),
          new Promise((_, reject) => signal.addEventListener("abort", () => reject(new Error("Timed out")), { once: true })),
        ]);
        const contentType = imageType(bytes);
        if (!contentType) throw new Error("The provider did not return an image");
        await this.images.put(key, bytes, { httpMetadata: { contentType }, customMetadata: { provider: this.providerName } });
        console.log(JSON.stringify({ event: "generated", provider: this.providerName, milliseconds: this.now() - started, today: used + 1 }));
        return { bytes, contentType };
      } catch (error) {
        lastError = error;
      }
    }
    console.error(JSON.stringify({ event: "failed", provider: this.providerName, message: String(lastError?.message ?? lastError) }));
    throw lastError;
  }
}
