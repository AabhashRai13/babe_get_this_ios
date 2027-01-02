import { clientSecret, type AppleSettings } from "./client-secret.ts";

const APPLE = "https://appleid.apple.com";

export type Dependencies = {
  /** Null until every APPLE_* secret is set. */
  settings: AppleSettings | null;
  isSignedIn: (authorization: string) => Promise<boolean>;
  fetch: (url: string, init: RequestInit) => Promise<Response>;
  nowSeconds: () => number;
};

/**
 * GET answers 204 when an Apple account can be disconnected, so that the app asks for a fresh Apple
 * authorisation only when it will be used. POST { authorization_code } disconnects it.
 */
export async function handle(request: Request, dependencies: Dependencies): Promise<Response> {
  const { settings } = dependencies;
  if (request.method !== "GET" && request.method !== "POST") return answer(405);
  if (!settings) return answer(503);
  if (!await dependencies.isSignedIn(request.headers.get("Authorization") ?? "")) return answer(401);
  if (request.method === "GET") return answer(204);

  const code = await authorizationCode(request);
  if (!code) return answer(400);
  return answer(await revokeAccess(code, settings, dependencies) ? 204 : 502);
}

async function authorizationCode(request: Request): Promise<string | null> {
  const body = await request.json().catch(() => null);
  const code = body?.authorization_code;
  return typeof code === "string" && code !== "" ? code : null;
}

async function revokeAccess(code: string, settings: AppleSettings, dependencies: Dependencies): Promise<boolean> {
  try {
    const credentials = {
      client_id: settings.clientId,
      client_secret: await clientSecret(settings, dependencies.nowSeconds()),
    };
    const post = (path: string, form: Record<string, string>) =>
      dependencies.fetch(`${APPLE}${path}`, {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ ...credentials, ...form }).toString(),
      });

    const exchanged = await post("/auth/token", { grant_type: "authorization_code", code });
    if (!exchanged.ok) return false;
    const { refresh_token: token } = await exchanged.json();
    if (!token) return false;
    const revoked = await post("/auth/revoke", { token, token_type_hint: "refresh_token" });
    return revoked.ok;
  } catch {
    return false;
  }
}

function answer(status: number): Response {
  return new Response(null, { status });
}
