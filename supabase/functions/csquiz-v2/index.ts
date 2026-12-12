const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, apikey, authorization",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
  "Cache-Control": "no-store",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: cors });
const actions = new Set(["signup","register","profile","create","join","state","guess","leave","resume"]);
Deno.serve(async (req: Request) => {
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers:cors});
  if(req.method!=="POST")return json({error:"Method not allowed"},405);
  try {
    const raw=await req.text();
    if(raw.length>4000)return json({error:"Za duże zapytanie."},413);
    const input=JSON.parse(raw);
    if(!input||!actions.has(input.action))return json({error:"Nieznana operacja."},400);
    const base=Deno.env.get("SUPABASE_URL");
    const legacy=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const secret=legacy||JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS")||"{}").default;
    const anon=Deno.env.get("SUPABASE_ANON_KEY")||JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")||"{}").default;
    if(!base||!secret||!anon)return json({error:"Serwer nie jest skonfigurowany."},503);
    const admin:Record<string,string>={"apikey":secret,"Content-Type":"application/json"};
    if(legacy)admin.Authorization="Bearer "+legacy;
    const rpc=async(name:string,body:unknown)=>fetch(base+"/rest/v1/rpc/"+name,{method:"POST",headers:admin,body:JSON.stringify(body)});
    if(input.action==="signup"){
      const email=typeof input.email==="string"?input.email.trim().toLowerCase():"";
      const nickname=typeof input.nickname==="string"?input.nickname.trim():"";
      if(!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)||email.length>254||nickname.length<2||nickname.length>24||typeof input.password!=="string"||input.password.length<8||input.password.length>72)return json({error:"Podaj poprawny e-mail, nick (2–24 znaki) i hasło (8–72 znaki)."},400);
      const ip=req.headers.get("cf-connecting-ip")||req.headers.get("x-forwarded-for")?.split(",")[0]||"unknown";
      const hash=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(ip));
      const key=Array.from(new Uint8Array(hash),x=>x.toString(16).padStart(2,"0")).join("");
      const allowed=await rpc("csquiz_allow_signup",{ip:key});
      if(!allowed.ok||await allowed.json()!==true)return json({error:"Za dużo rejestracji. Spróbuj później."},429);
      // The site explicitly uses unverified-email accounts for now. No email is sent.
      const created=await fetch(base+"/auth/v1/admin/users",{method:"POST",headers:admin,body:JSON.stringify({email,password:input.password,email_confirm:true,user_metadata:{nickname}})});
      if(!created.ok)return json({error:"Nie udało się utworzyć konta. Jeśli już je masz, zaloguj się."},400);
      return json({ok:true});
    }
    const token=req.headers.get("authorization");
    if(!token?.startsWith("Bearer "))return json({error:"Zaloguj się."},401);
    const auth=await fetch(base+"/auth/v1/user",{headers:{apikey:anon,Authorization:token}});
    if(!auth.ok)return json({error:"Sesja wygasła. Zaloguj się ponownie."},401);
    const user=await auth.json();
    if(!user.id)return json({error:"Sesja nieprawidłowa."},401);
    if(["join","state","guess","leave"].includes(input.action)&&(typeof input.room_code!=="string"||!/^[a-f0-9]{8}$/i.test(input.room_code)))return json({error:"Kod pokoju musi mieć 8 znaków."},400);
    if(input.action==="guess"&&(typeof input.guess!=="string"||input.guess.length>80))return json({error:"Nieznany zawodnik."},400);
    const response=await rpc("csquiz_action_v2",{action:input.action,auth_user:user.id,room_code:input.room_code??null,nickname:user.user_metadata?.nickname??null,guess:input.guess??null});
    const data=await response.json();
    if(!response.ok)return json({error:data.code==="P0001"?data.message:"Błąd serwera. Spróbuj ponownie."},data.code==="P0001"?400:500);
    return json(data);
  }catch{return json({error:"Błąd połączenia lub nieprawidłowe zapytanie."},400)}
});
