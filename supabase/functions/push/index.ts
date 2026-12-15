// supabase/functions/push/index.ts
//
// Android pushes (FCM) for new inbox notifications. Setup: supabase/README.md,
// "Push notifications". Deployed WITHOUT JWT verification (the database
// calls it with the shared secret instead):
//   supabase functions deploy push --no-verify-jwt
// Secrets: PUSH_SECRET (same text as the vault secret push_secret) and
// FCM_SERVICE_ACCOUNT (the Firebase service account JSON file's contents).

import { handle } from "./handler.ts";

const url = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const account = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") ?? "{}");

const b64url = (data: string | ArrayBuffer) =>
  btoa(typeof data === "string" ? data : String.fromCharCode(...new Uint8Array(data)))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

let cached: { token: string; expires: number } | null = null;

// Google OAuth token from the service account (signed JWT grant), reused
// until shortly before it expires.
async function accessToken(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cached && cached.expires > now + 60) return cached.token;
  const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = b64url(JSON.stringify({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const pem = String(account.private_key ?? "")
    .replace(/-----[^-]+-----/g, "").replace(/\s/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    Uint8Array.from(atob(pem), (c) => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${claims}`),
  );
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  });
  if (!res.ok) throw new Error(`Google token: ${res.status} ${await res.text()}`);
  const body = await res.json();
  cached = { token: body.access_token, expires: now + Number(body.expires_in ?? 3600) };
  return cached.token;
}

Deno.serve((req) =>
  handle(req, {
    secret: Deno.env.get("PUSH_SECRET") ?? "",
    async send(message) {
      return fetch(
        `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${await accessToken()}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify(message),
        },
      );
    },
    async drop(token) {
      await fetch(`${url}/rest/v1/rpc/unregister_push_token`, {
        method: "POST",
        headers: { apikey: anonKey, "Content-Type": "application/json" },
        body: JSON.stringify({ p_token: token }),
      });
    },
  })
);
