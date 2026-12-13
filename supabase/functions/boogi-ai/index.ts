// Shared 부기 AI: forwards the 부기 app's Gemini requests with a key kept on
// the server, so no key is ever in the app. The key is the Edge Function
// secret GEMINI_KEY when set, otherwise the Vault secret boogi_gemini_key
// (read through public.boogi_ai_key, which only the service role can call).
//
// The app sends POST {model, request} with its publishable key in `apikey`
// and its participant code in `x-boogi-device`. Only generateContent on a
// few Flash models is allowed, only the fields the app uses are passed on,
// and each phone has a daily limit (public.boogi_ai_take). Nothing the
// person sends is stored.
//
// The web trial (GitHub Pages) calls from a browser, so that one origin gets
// CORS headers. Phones send no Origin and are not affected.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const PUBLISHABLE_KEY = "sb_publishable_PNaF5Y3GUznceaxcNtAeIg_MYWK9vaq";
const MODELS = new Set([
  "gemini-3.5-flash-lite",
  "gemini-flash-lite-latest",
  "gemini-3.5-flash",
  "gemini-flash-latest",
]);
const FIELDS = ["contents", "systemInstruction", "generationConfig"];
const MAX_BODY = 8 * 1024 * 1024;
const MAX_OUTPUT = 4096;
const DEVICE = /^[A-Za-z0-9-]{4,40}$/;
const WEB_ORIGINS = new Set(["https://summerjiwon.github.io"]);

function cors(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") ?? "";
  if (!WEB_ORIGINS.has(origin)) return {};
  return {
    "access-control-allow-origin": origin,
    "access-control-allow-methods": "POST, OPTIONS",
    "access-control-allow-headers": "apikey, authorization, content-type, x-boogi-device, x-client-info",
    "access-control-max-age": "86400",
    vary: "Origin",
  };
}

function answer(status: number, error: string): Response {
  return new Response(
    JSON.stringify({ error: { code: status, status: error, message: error } }),
    { status, headers: { "content-type": "application/json" } },
  );
}

async function rpc(name: string, args: Record<string, unknown>): Promise<unknown> {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return null;
  const response = await fetch(`${url}/rest/v1/rpc/${name}`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      apikey: key,
      authorization: `Bearer ${key}`,
    },
    body: JSON.stringify(args),
  });
  return response.ok ? await response.json() : null;
}

async function take(device: string): Promise<boolean> {
  return (await rpc("boogi_ai_take", { p_device: device })) === true;
}

// The Vault key is read at most every ten minutes, so a replaced key is
// picked up without a redeploy.
let vaultKey: { value: string; at: number } | null = null;

async function geminiKey(): Promise<string | null> {
  const secret = Deno.env.get("GEMINI_KEY");
  if (secret) return secret;
  if (vaultKey && Date.now() - vaultKey.at < 10 * 60 * 1000) return vaultKey.value;
  const value = await rpc("boogi_ai_key", {});
  if (typeof value !== "string" || value.length === 0) return null;
  vaultKey = { value, at: Date.now() };
  return value;
}

Deno.serve(async (req: Request) => {
  const headers = cors(req);
  if (req.method === "OPTIONS") {
    return new Response(null, { status: headers["access-control-allow-origin"] ? 204 : 403, headers });
  }
  const response = await handle(req);
  for (const [name, value] of Object.entries(headers)) response.headers.set(name, value);
  return response;
});

async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return answer(405, "METHOD_NOT_ALLOWED");
  if (req.headers.get("apikey") !== PUBLISHABLE_KEY) {
    return answer(401, "UNAUTHENTICATED");
  }
  const device = req.headers.get("x-boogi-device") ?? "";
  if (!DEVICE.test(device)) return answer(400, "INVALID_DEVICE");
  const length = Number(req.headers.get("content-length") ?? "0");
  if (length > MAX_BODY) return answer(413, "TOO_LARGE");

  let model: unknown;
  let request: Record<string, unknown>;
  try {
    const text = await req.text();
    if (text.length > MAX_BODY) return answer(413, "TOO_LARGE");
    const body = JSON.parse(text);
    model = body?.model;
    request = body?.request;
    if (typeof request !== "object" || request === null) throw new Error();
  } catch {
    return answer(400, "INVALID_ARGUMENT");
  }
  if (typeof model !== "string" || !MODELS.has(model)) {
    return answer(404, "MODEL_NOT_ALLOWED");
  }

  const gemini = await geminiKey();
  if (!gemini) return answer(403, "NOT_CONFIGURED");
  if (!(await take(device))) return answer(429, "RESOURCE_EXHAUSTED");

  const forward: Record<string, unknown> = {};
  for (const field of FIELDS) {
    if (field in request) forward[field] = request[field];
  }
  const config = (forward.generationConfig ?? {}) as Record<string, unknown>;
  const asked = Number(config.maxOutputTokens ?? MAX_OUTPUT);
  forward.generationConfig = {
    ...config,
    maxOutputTokens: Math.min(Number.isFinite(asked) ? asked : MAX_OUTPUT, MAX_OUTPUT),
  };

  try {
    const response = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent`,
      {
        method: "POST",
        headers: { "content-type": "application/json", "x-goog-api-key": gemini },
        body: JSON.stringify(forward),
        signal: AbortSignal.timeout(85_000),
      },
    );
    // A free-tier key answers 429 when too many ask in the same minute. The
    // app takes 503 as "busy": it tries again, then the lighter model, which
    // has its own free allowance. 429 from this server means the day is used up.
    if (response.status === 429) {
      await response.body?.cancel();
      return answer(503, "UPSTREAM_BUSY");
    }
    // Gemini's own answer, so the app reads errors the same way as before;
    // a key problem on the server is not the family's to fix.
    if (response.status === 400 || response.status === 401 || response.status === 403) {
      const text = await response.text();
      if (text.includes("API_KEY")) return answer(403, "SERVER_KEY_INVALID");
      return new Response(text, {
        status: response.status,
        headers: { "content-type": "application/json" },
      });
    }
    return new Response(response.body, {
      status: response.status,
      headers: { "content-type": "application/json" },
    });
  } catch {
    return answer(504, "UPSTREAM_TIMEOUT");
  }
}
