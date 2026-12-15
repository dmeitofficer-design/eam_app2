// deno test supabase/functions/push/
import { assertEquals } from "jsr:@std/assert@1";
import { type Deps, fcmMessage, handle } from "./handler.ts";

function deps(status = 200): Deps & { sent: unknown[]; dropped: string[] } {
  const sent: unknown[] = [];
  const dropped: string[] = [];
  return {
    sent,
    dropped,
    secret: "s3cret",
    send: (m) => {
      sent.push(m);
      return Promise.resolve(new Response("{}", { status }));
    },
    drop: (t) => {
      dropped.push(t);
      return Promise.resolve();
    },
  };
}

const call = (d: Deps, body: unknown, secret = "s3cret") =>
  handle(
    new Request("http://x", {
      method: "POST",
      headers: { "x-push-secret": secret },
      body: JSON.stringify(body),
    }),
    d,
  );

const push = { tokens: ["a", "b"], title: "Challan CN0007 approved", body: "BRAC", link: "/challans/1" };

Deno.test("sends one message per phone, opening the link on tap", async () => {
  const d = deps();
  const res = await call(d, push);
  assertEquals(await res.json(), { sent: 2 });
  assertEquals(d.sent, [fcmMessage("a", push), fcmMessage("b", push)]);
  assertEquals(fcmMessage("a", push).message.data, { link: "/challans/1" });
  assertEquals(fcmMessage("a", push).message.android.notification.channel_id, "inbox");
});

Deno.test("wrong or missing secret → 403, nothing sent", async () => {
  const d = deps();
  assertEquals((await call(d, push, "nope")).status, 403);
  const open = { ...deps(), secret: "" };
  assertEquals((await call(open, push, "")).status, 403);
  assertEquals(d.sent.length, 0);
});

Deno.test("bad body → 400", async () => {
  assertEquals((await call(deps(), { title: "x" })).status, 400);
});

Deno.test("tokens FCM no longer knows are dropped", async () => {
  const d = deps(404);
  assertEquals(await (await call(d, push)).json(), { sent: 0 });
  assertEquals(d.dropped, ["a", "b"]);
});

Deno.test("no link → opens the inbox", () => {
  assertEquals(fcmMessage("a", { tokens: [], title: "t" }).message.data.link, "/notifications");
});
