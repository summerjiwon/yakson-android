// Shared 부기 AI: forwards the 부기 app's Gemini requests with the key kept
// in the Edge Function secret GEMINI_KEY, so no key is ever in the app.
//
// The app sends POST {model, request} with its publishable key in `apikey`
// and its participant code in `x-boogi-device`. Only generateContent on a
// few Flash models is allowed, only the fields the app uses are passed on,
// and each phone has a daily limit (public.boogi_ai_take). Nothing the
// person sends is stored.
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

function answer(status: number, error: string): Response {
  return new Response(
    JSON.stringify({ error: { code: status, status: error, message: error } }),
    { status, headers: { "content-type": "application/json" } },
  );
}

async function take(device: string): Promise<boolean> {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) return false;
  const response = await fetch(`${url}/rest/v1/rpc/boogi_ai_take`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      apikey: key,
      authorization: `Bearer ${key}`,
    },
    body: JSON.stringify({ p_device: device }),
  });
  return response.ok && (await response.json()) === true;
}

Deno.serve(async (req: Request) => {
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

  const gemini = Deno.env.get("GEMINI_KEY");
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
});
