export type AppleSettings = {
  teamId: string;
  keyId: string;
  /** The app's bundle id. */
  clientId: string;
  /** The contents of the .p8 file. */
  privateKey: string;
};

const LIFETIME_SECONDS = 300;

/** The short-lived ES256 token Apple takes as `client_secret`. */
export async function clientSecret(settings: AppleSettings, nowSeconds: number): Promise<string> {
  const header = { alg: "ES256", kid: settings.keyId, typ: "JWT" };
  const payload = {
    iss: settings.teamId,
    iat: nowSeconds,
    exp: nowSeconds + LIFETIME_SECONDS,
    aud: "https://appleid.apple.com",
    sub: settings.clientId,
  };
  const unsigned = `${encodedJson(header)}.${encodedJson(payload)}`;
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" },
    await signingKey(settings.privateKey),
    new TextEncoder().encode(unsigned),
  );
  return `${unsigned}.${base64Url(new Uint8Array(signature))}`;
}

function signingKey(pem: string): Promise<CryptoKey> {
  const base64 = pem.replace(/-----[A-Z ]+-----/g, "").replace(/\\n|\s/g, "");
  const der = Uint8Array.from(atob(base64), (character) => character.charCodeAt(0));
  return crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
}

function encodedJson(value: unknown): string {
  return base64Url(new TextEncoder().encode(JSON.stringify(value)));
}

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
