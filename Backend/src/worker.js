import { DurableObject } from "cloudflare:workers";
import { handle } from "./handler.js";
import { providers } from "./providers.js";
import { StudioCore } from "./studio.js";

export class Studio extends DurableObject {
  constructor(state, env) {
    super(state, env);
    this.core = new StudioCore({
      storage: state.storage,
      images: env.IMAGES,
      provider: providers[env.IMAGE_PROVIDER],
      providerName: env.IMAGE_PROVIDER,
      env,
      dailyLimit: Number(env.DAILY_LIMIT) || 0,
    });
  }

  // Errors lose their class between objects, so the outcome is returned as a value.
  async picture(key, prompt) {
    try {
      return { picture: await this.core.picture(key, prompt) };
    } catch (error) {
      return { error: error?.name ?? "Error" };
    }
  }
}

export default {
  fetch(request, env) {
    return handle(request, {
      images: env.IMAGES,
      providerName: env.IMAGE_PROVIDER,
      provider: providers[env.IMAGE_PROVIDER],
      allow: async (request) => (await env.PER_ADDRESS.limit({ key: request.headers.get("cf-connecting-ip") ?? "unknown" })).success,
      draw: async (key, prompt) => {
        const studio = env.STUDIO.get(env.STUDIO.idFromName("main"));
        const outcome = await studio.picture(key, prompt);
        if (outcome.error) throw Object.assign(new Error(outcome.error), { name: outcome.error });
        return outcome.picture;
      },
    });
  },
};
