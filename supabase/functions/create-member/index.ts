// Creates a Cavey member account. Only a signed-in admin may call it.
//
// Creating a login needs the project's secret key, which must never be inside the
// app. It stays here on Supabase's server, and this function decides who may use it.

type Body = { full_name?: unknown; phone?: unknown; password?: unknown };

const base = Deno.env.get("SUPABASE_URL") ?? "";

/** Supabase provides these keys itself. Newer projects list them by name. */
function key(list: string, legacy: string): string {
  try {
    const keys = JSON.parse(Deno.env.get(list) ?? "") as Record<string, string>;
    const found = keys.default ?? Object.values(keys)[0];
    if (found) return found;
  } catch { /* not set on this project */ }
  return Deno.env.get(legacy) ?? "";
}

function answer(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function adminHeaders(secret: string): Record<string, string> {
  const headers: Record<string, string> = { apikey: secret, "Content-Type": "application/json" };
  // Older keys are tokens and also belong in Authorization. Newer ones (sb_secret_) don't.
  if (!secret.startsWith("sb_")) headers.Authorization = `Bearer ${secret}`;
  return headers;
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method !== "POST") return answer(405, { message: "Use POST" });

  // Ask the database who is calling. It checks the token and knows who is an admin.
  const caller = request.headers.get("Authorization") ?? "";
  if (!caller.startsWith("Bearer ")) return answer(401, { message: "Not signed in" });
  const who = await fetch(`${base}/rest/v1/rpc/my_status`, {
    method: "POST",
    headers: {
      apikey: key("SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY"),
      Authorization: caller,
      "Content-Type": "application/json",
    },
    body: "{}",
  });
  if (!who.ok) return answer(401, { message: "Not signed in" });
  const me = await who.json();
  if (me?.is_admin !== true) return answer(403, { code: "42501", message: "Only an admin can do this" });

  let body: Body;
  try {
    body = await request.json();
  } catch {
    return answer(400, { code: "22023", message: "Something is missing. Try again" });
  }
  const name = typeof body.full_name === "string" ? body.full_name.trim() : "";
  const phone = typeof body.phone === "string" ? body.phone : "";
  const password = typeof body.password === "string" ? body.password : "";
  if (name.length < 1 || name.length > 80) return answer(400, { code: "22023", message: "Enter the member's name" });
  if (!/^[1-9][0-9]{7,14}$/.test(phone)) return answer(400, { code: "22023", message: "Enter a full phone number" });
  if (password.length < 8 || new TextEncoder().encode(password).length > 72) {
    return answer(400, { code: "22023", message: "A password needs 8 to 72 characters" });
  }

  const made = await fetch(`${base}/auth/v1/admin/users`, {
    method: "POST",
    headers: adminHeaders(key("SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY")),
    body: JSON.stringify({
      email: `${phone}@phone.cavey.invalid`,
      password,
      email_confirm: true,
      user_metadata: { full_name: name },
    }),
  });
  const result = await made.json().catch(() => ({}));
  if (made.ok && result?.id) return answer(201, { id: result.id });
  if (result?.error_code === "email_exists" || result?.error_code === "user_already_exists") {
    return answer(422, { code: "email_exists", message: "This number already has an account" });
  }
  if (result?.error_code === "weak_password") return answer(422, { code: "weak_password", message: "Choose a stronger password" });
  console.error("create user failed", made.status, result?.error_code ?? "", result?.msg ?? result?.message ?? "");
  return answer(500, { message: "The account could not be created" });
});
