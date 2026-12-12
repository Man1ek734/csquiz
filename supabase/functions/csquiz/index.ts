const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, apikey",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: cors });
const actions = new Set(["register", "profile", "create", "join", "state", "guess", "leave"]);
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);
  try {
    const raw = await req.text();
    if (raw.length > 3000) return json({ error: "Za duże zapytanie." }, 413);
    const input = JSON.parse(raw);
    if (!input || !actions.has(input.action)) return json({error:"Nieznana operacja."},400);
    if (input.action !== "register" && (typeof input.token !== "string" || !/^[0-9a-f-]{72}$/.test(input.token))) return json({error:"Sesja nieprawidłowa."},401);
    if (input.action === "register" && (typeof input.nickname !== "string" || input.nickname.trim().length < 1 || input.nickname.trim().length > 24)) return json({error:"Podaj nick (1–24 znaki)."},400);
    if (["join","state","guess","leave"].includes(input.action) && (typeof input.room_code !== "string" || !/^[a-f0-9]{8}$/i.test(input.room_code))) return json({error:"Kod pokoju musi mieć 8 znaków."},400);
    if (input.action === "guess" && (typeof input.guess !== "string" || input.guess.length > 40)) return json({error:"Nieznany zawodnik."},400);
    const base = Deno.env.get("SUPABASE_URL");
    const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const secret = legacy || JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") || "{}").default;
    if (!base || !secret) return json({error:"Serwer nie jest skonfigurowany."},503);
    const headers: Record<string,string> = {"apikey":secret,"Content-Type":"application/json"};
    if (legacy) headers.Authorization = "Bearer " + legacy;
    const response = await fetch(base + "/rest/v1/rpc/csquiz_action", {
      method: "POST", headers,
      body: JSON.stringify({action:input.action,token:input.token ?? null,room_code:input.room_code ?? null,nickname:input.nickname ?? null,guess:input.guess ?? null})
    });
    const data = await response.json();
    if (!response.ok) return json({error:data.code === "P0001" ? data.message : "Błąd serwera. Spróbuj ponownie."},data.code === "P0001" ? 400 : 500);
    return json(data);
  } catch { return json({error:"Błąd połączenia lub nieprawidłowe zapytanie."},400); }
});
