// Disconnects Sign in with Apple when an account is deleted. Secrets, set by the owner:
// APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_CLIENT_ID (the bundle id) and APPLE_PRIVATE_KEY (the .p8 file).
import type { AppleSettings } from "./client-secret.ts";
import { handle } from "./handler.ts";

function appleSettings(): AppleSettings | null {
  const teamId = Deno.env.get("APPLE_TEAM_ID");
  const keyId = Deno.env.get("APPLE_KEY_ID");
  const clientId = Deno.env.get("APPLE_CLIENT_ID");
  const privateKey = Deno.env.get("APPLE_PRIVATE_KEY");
  return teamId && keyId && clientId && privateKey ? { teamId, keyId, clientId, privateKey } : null;
}

async function isSignedIn(authorization: string): Promise<boolean> {
  const response = await fetch(`${Deno.env.get("SUPABASE_URL")}/auth/v1/user`, {
    headers: { Authorization: authorization, apikey: Deno.env.get("SUPABASE_ANON_KEY") ?? "" },
  });
  return response.ok;
}

Deno.serve((request) =>
  handle(request, {
    settings: appleSettings(),
    isSignedIn,
    fetch,
    nowSeconds: () => Math.floor(Date.now() / 1000),
  })
);
