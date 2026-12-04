// Supabase Edge Function: sends a push notification (FCM) for every new message.
// Trigger it with a Database Webhook on public.messages (INSERT).
//
// Secrets needed (supabase secrets set ...):
//   FIREBASE_SERVICE_ACCOUNT  = the full service-account JSON (one line)
//   WEBHOOK_SECRET            = any random string (also set as header x-webhook-secret in the webhook)
import { createClient } from "npm:@supabase/supabase-js@2";
import { SignJWT, importPKCS8 } from "npm:jose@5";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

async function fcmAccessToken(sa: Record<string, string>): Promise<string> {
  const key = await importPKCS8(sa.private_key, "RS256");
  const now = Math.floor(Date.now() / 1000);
  const jwt = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setSubject(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const json = await res.json();
  return json.access_token as string;
}

function preview(m: Record<string, string>): string {
  switch (m.message_type) {
    case "image": return "📷 Photo";
    case "audio": return "🎤 Voice message";
    case "file": return `📎 ${m.content || "File"}`;
    default: return (m.content || "").slice(0, 140);
  }
}

Deno.serve(async (req) => {
  if (req.headers.get("x-webhook-secret") !== Deno.env.get("WEBHOOK_SECRET")) {
    return new Response("forbidden", { status: 403 });
  }
  const payload = await req.json();
  const m = payload.record as Record<string, string>;
  if (!m || payload.type !== "INSERT" || m.deleted_at) return new Response("skip");

  const { data: conv } = await supabase
    .from("conversations").select("id, kind, title").eq("id", m.conversation_id).single();
  const { data: sender } = await supabase
    .from("profiles").select("display_name, username").eq("id", m.sender_id).single();
  const senderName = (sender?.display_name || "").trim() || `@${sender?.username ?? ""}`;
  const title = conv?.kind === "group" ? `${senderName} • ${conv?.title ?? ""}` : senderName;

  // Recipients: everyone in the chat except the sender and anyone who muted it.
  const { data: members } = await supabase
    .from("conversation_members").select("user_id, muted").eq("conversation_id", m.conversation_id);
  const userIds = (members ?? []).filter((x) => x.user_id !== m.sender_id && !x.muted).map((x) => x.user_id);
  if (userIds.length === 0) return new Response("no recipients");

  const { data: tokens } = await supabase.from("device_tokens").select("token").in("user_id", userIds);
  if (!tokens || tokens.length === 0) return new Response("no tokens");

  const sa = JSON.parse(Deno.env.get("FIREBASE_SERVICE_ACCOUNT")!);
  const accessToken = await fcmAccessToken(sa);
  const url = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;

  await Promise.all(tokens.map(async (t) => {
    const res = await fetch(url, {
      method: "POST",
      headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token: t.token,
          notification: { title, body: preview(m) },
          android: { priority: "HIGH", notification: { channel_id: "high_importance_channel", sound: "default" } },
          data: { conversation_id: m.conversation_id },
        },
      }),
    });
    if (res.status === 404 || res.status === 400) {
      // Token is no longer valid.
      await supabase.from("device_tokens").delete().eq("token", t.token);
    }
  }));
  return new Response("ok");
});
