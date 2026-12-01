// RecKip — send pending expiry reminders by email (Resend).
// Deploy:  supabase functions deploy send-reminders --no-verify-jwt
// Secrets: supabase secrets set RESEND_API_KEY=... REMINDER_FROM="RecKip <reminders@yourdomain.com>"
// Schedule after generate_due_reminders(), e.g. pg_cron + pg_net at 03:05 daily.
import { createClient } from "npm:@supabase/supabase-js@2";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);
const RESEND_API_KEY = Deno.env.get("RESEND_API_KEY");
const FROM = Deno.env.get("REMINDER_FROM") ?? "RecKip <onboarding@resend.dev>";

Deno.serve(async () => {
  const { data: rows, error } = await supabase
    .from("reminders")
    .select("id, user_id, due_on, days_before, note_id, records(title), notes(title, body), profiles(full_name)")
    .eq("status", "pending")
    .limit(500);
  if (error) return new Response(error.message, { status: 500 });

  let sent = 0;
  for (const r of rows ?? []) {
    const { data: user } = await supabase.auth.admin.getUserById(r.user_id);
    const email = user?.user?.email;
    // deno-lint-ignore no-explicit-any
    const rec = r as any;
    const person = rec.profiles?.full_name ?? "";
    let subject: string;
    let text: string;
    if (r.note_id) {
      const noteTitle = rec.notes?.title || "Your note";
      subject = `Reminder: ${noteTitle}`;
      text = `${noteTitle}${person ? ` (${person})` : ""}\n\n${rec.notes?.body ?? ""}`;
    } else {
      const title = rec.records?.title ?? "A record";
      subject = `${title} for ${person} expires in ${r.days_before} day${r.days_before === 1 ? "" : "s"}`;
      text = `${subject} (on ${r.due_on}).\n\nOpen RecKip to renew it or update the expiry date.`;
    }

    if (email && RESEND_API_KEY) {
      const res = await fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: { Authorization: `Bearer ${RESEND_API_KEY}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          from: FROM,
          to: email,
          subject,
          text,
        }),
      });
      if (!res.ok) continue;
    }
    await supabase.from("reminders")
      .update({ status: "sent", sent_at: new Date().toISOString() })
      .eq("id", r.id);
    sent++;
  }
  return Response.json({ processed: rows?.length ?? 0, sent });
});
