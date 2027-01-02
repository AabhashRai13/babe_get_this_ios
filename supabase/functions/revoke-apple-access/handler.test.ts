// Run by scripts/tests/server-functions.test.sh.
import assert from "node:assert/strict";
import { test } from "node:test";
import { handle, type Dependencies } from "./handler.ts";

const NOW = 1_800_000_000;
const keyPair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
const pkcs8 = Buffer.from(await crypto.subtle.exportKey("pkcs8", keyPair.privateKey)).toString("base64");
const settings = {
  teamId: "TEAM123456",
  keyId: "KEY1234567",
  clientId: "com.example.app",
  privateKey: `-----BEGIN PRIVATE KEY-----\n${pkcs8.match(/.{1,64}/g)!.join("\n")}\n-----END PRIVATE KEY-----\n`,
};

type AppleCall = { url: string; form: URLSearchParams };

function appleAnswering(answers: Record<string, () => Response>) {
  const calls: AppleCall[] = [];
  const fetch = async (url: string, init: RequestInit) => {
    calls.push({ url, form: new URLSearchParams(String(init.body)) });
    return answers[url]();
  };
  return { calls, fetch };
}

const TOKEN_URL = "https://appleid.apple.com/auth/token";
const REVOKE_URL = "https://appleid.apple.com/auth/revoke";

function dependencies(overrides: Partial<Dependencies> = {}): Dependencies {
  return {
    settings,
    isSignedIn: async (authorization) => authorization === "Bearer user-token",
    fetch: async () => { throw new Error("Apple must not be called"); },
    nowSeconds: () => NOW,
    ...overrides,
  };
}

function request(method: string, body?: unknown, authorization = "Bearer user-token") {
  return new Request("http://localhost/revoke-apple-access", {
    method,
    headers: { Authorization: authorization },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

test("exchanges the code and revokes the refresh token it gets", async () => {
  const apple = appleAnswering({
    [TOKEN_URL]: () => Response.json({ access_token: "access", refresh_token: "refresh" }),
    [REVOKE_URL]: () => new Response(null, { status: 200 }),
  });

  const response = await handle(request("POST", { authorization_code: "code-1" }), dependencies({ fetch: apple.fetch }));

  assert.equal(response.status, 204);
  assert.deepEqual(apple.calls.map((call) => call.url), [TOKEN_URL, REVOKE_URL]);
  const [exchange, revoke] = apple.calls.map((call) => call.form);
  assert.equal(exchange.get("grant_type"), "authorization_code");
  assert.equal(exchange.get("code"), "code-1");
  assert.equal(exchange.get("client_id"), "com.example.app");
  assert.equal(revoke.get("token"), "refresh");
  assert.equal(revoke.get("token_type_hint"), "refresh_token");
});

test("signs the client secret the way Apple asks for it", async () => {
  const apple = appleAnswering({
    [TOKEN_URL]: () => Response.json({ refresh_token: "refresh" }),
    [REVOKE_URL]: () => new Response(null, { status: 200 }),
  });
  await handle(request("POST", { authorization_code: "code-1" }), dependencies({ fetch: apple.fetch }));

  const [header, payload, signature] = apple.calls[0].form.get("client_secret")!.split(".");
  const decoded = (part: string) => JSON.parse(Buffer.from(part, "base64url").toString());
  assert.deepEqual(decoded(header), { alg: "ES256", kid: "KEY1234567", typ: "JWT" });
  assert.deepEqual(decoded(payload), {
    iss: "TEAM123456", iat: NOW, exp: NOW + 300, aud: "https://appleid.apple.com", sub: "com.example.app",
  });
  assert.ok(await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" }, keyPair.publicKey,
    Buffer.from(signature, "base64url"), Buffer.from(`${header}.${payload}`)));
});

test("says it is ready without calling Apple", async () => {
  assert.equal((await handle(request("GET"), dependencies())).status, 204);
});

test("is not ready until the Apple key is set", async () => {
  for (const method of ["GET", "POST"]) {
    const body = method === "POST" ? { authorization_code: "code-1" } : undefined;
    assert.equal((await handle(request(method, body), dependencies({ settings: null }))).status, 503);
  }
});

test("refuses a caller who is not signed in", async () => {
  const response = await handle(request("POST", { authorization_code: "code-1" }, "Bearer public-key"), dependencies());
  assert.equal(response.status, 401);
});

test("refuses a request without a code", async () => {
  for (const body of [{}, { authorization_code: "" }, { authorization_code: 7 }, null, "text"]) {
    assert.equal((await handle(request("POST", body), dependencies())).status, 400);
  }
  const notJson = new Request("http://localhost/", {
    method: "POST", headers: { Authorization: "Bearer user-token" }, body: "not json",
  });
  assert.equal((await handle(notJson, dependencies())).status, 400);
});

test("refuses other methods", async () => {
  assert.equal((await handle(request("DELETE"), dependencies())).status, 405);
});

test("reports a code Apple turns down, and revokes nothing", async () => {
  const apple = appleAnswering({ [TOKEN_URL]: () => Response.json({ error: "invalid_grant" }, { status: 400 }) });
  const response = await handle(request("POST", { authorization_code: "old" }), dependencies({ fetch: apple.fetch }));
  assert.equal(response.status, 502);
  assert.equal(apple.calls.length, 1);
});

test("reports a failed revocation", async () => {
  const apple = appleAnswering({
    [TOKEN_URL]: () => Response.json({ refresh_token: "refresh" }),
    [REVOKE_URL]: () => new Response(null, { status: 500 }),
  });
  const response = await handle(request("POST", { authorization_code: "code-1" }), dependencies({ fetch: apple.fetch }));
  assert.equal(response.status, 502);
});

test("reports Apple being unreachable", async () => {
  const unreachable = async () => { throw new TypeError("network"); };
  const response = await handle(request("POST", { authorization_code: "code-1" }), dependencies({ fetch: unreachable }));
  assert.equal(response.status, 502);
});
