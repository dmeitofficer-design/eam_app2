// supabase/functions/push/handler.ts
//
// Sends one inbox notification to a user's Android phones through FCM, for
// when the app is closed. Called only by the trigger in
// migrations/031_push_notifications.sql, which proves itself with the shared
// x-push-secret header.

export interface Push {
  tokens: string[];
  title: string;
  body?: string | null;
  link?: string | null;
}

export interface Deps {
  /** Shared with the database (vault secret push_secret). */
  secret: string;
  /** POSTs one FCM HTTP v1 message. */
  send(message: unknown): Promise<Response>;
  /** Forgets a token FCM no longer knows (app uninstalled, data cleared). */
  drop(token: string): Promise<void>;
}

/** FCM v1 message: shown by Android itself; a tap opens the app at `link`. */
export function fcmMessage(token: string, p: Push) {
  return {
    message: {
      token,
      notification: { title: p.title, body: p.body ?? "" },
      data: { link: p.link ?? "/notifications" },
      android: { priority: "high", notification: { channel_id: "inbox" } },
    },
  };
}

export async function handle(req: Request, deps: Deps): Promise<Response> {
  if (!deps.secret || req.headers.get("x-push-secret") !== deps.secret) {
    return new Response("forbidden", { status: 403 });
  }
  let p: Push;
  try {
    p = await req.json();
  } catch {
    return new Response("bad json", { status: 400 });
  }
  if (!Array.isArray(p.tokens) || typeof p.title !== "string") {
    return new Response("bad request", { status: 400 });
  }

  let sent = 0;
  for (const token of p.tokens) {
    const res = await deps.send(fcmMessage(token, p));
    if (res.ok) {
      sent++;
    } else if (res.status === 404) {
      await deps.drop(token); // UNREGISTERED
    } else {
      console.error("FCM", res.status, await res.text());
    }
  }
  return Response.json({ sent });
}
