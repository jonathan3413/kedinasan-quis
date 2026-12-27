import { createClient } from "https://esm.sh/@supabase/supabase-js@2.45.4";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info" };
const json = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });
const strong = (p: unknown) => typeof p === "string" && p.length >= 8 && /[a-z]/i.test(p) && /\d/.test(p);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const db = createClient(Deno.env.get("SUPABASE_URL")!, JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: { user } } = await db.auth.getUser((req.headers.get("authorization") ?? "").replace("Bearer ", ""));
  const { data: me } = await db.from("profiles").select("role,active").eq("id", user?.id ?? "00000000-0000-0000-0000-000000000000").maybeSingle();
  if (me?.role !== "admin" || !me.active) return json({ error: "Khusus admin" }, 403);
  const b = await req.json().catch(() => ({}));
  let error, target = b.id;
  if (b.action === "create") {
    if (!/^[a-z0-9._-]{3,30}$/.test(b.username ?? "") || !strong(b.password)) return json({ error: "Username atau password tidak valid" }, 400);
    const r = await db.auth.admin.createUser({ email: `${b.username}@${Deno.env.get("EMAIL_DOMAIN") ?? "kedinasan.internal"}`, password: b.password, email_confirm: true });
    error = r.error; target = b.username;
  } else {
    const { data: t } = await db.from("profiles").select("role").eq("id", b.id).maybeSingle();
    if (t?.role !== "user") return json({ error: "Hanya akun user yang dapat diubah" }, 400);
    if (b.action === "reset") {
      if (!strong(b.password)) return json({ error: "Password lemah" }, 400);
      error = (await db.auth.admin.updateUserById(b.id, { password: b.password })).error;
    } else if (b.action === "active") error = (await db.from("profiles").update({ active: !!b.active }).eq("id", b.id)).error;
    else if (b.action === "delete") error = (await db.auth.admin.deleteUser(b.id)).error;
    else return json({ error: "Aksi tidak dikenal" }, 400);
  }
  if (error) return json({ error: error.message }, 400);
  await db.from("audit_logs").insert({ actor: user!.id, action: "user_" + b.action, detail: target });
  return json({ ok: true });
});
