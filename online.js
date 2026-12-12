(() => {
  'use strict';
  const ENDPOINT='https://mahfhzqcdvonibhqcxpm.supabase.co/functions/v1/csquiz-v2';
  const PUBLISHABLE='sb_publishable_eQpT-YZILjPEuskciV17yg_gwLgNoBX';
  const SESSION='csquiz-auth-session-v2', ROOM='csquiz-auth-room-v2';
  const AUTH='https://mahfhzqcdvonibhqcxpm.supabase.co/auth/v1';
  const el=id=>document.getElementById(id);
  const panel=el('onlinePanel'), side=el('onlineSide');
  let session=null, room=null, stats=null, active=false, busy=false, polling=false, interval=null, currentView='', suggestionsIndex=0, matched=[];
  try{session=JSON.parse(sessionStorage.getItem(SESSION));room=JSON.parse(sessionStorage.getItem(ROOM));}catch{}
  const escape=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const persist=()=>{try{if(session)sessionStorage.setItem(SESSION,JSON.stringify(session));else sessionStorage.removeItem(SESSION);if(room)sessionStorage.setItem(ROOM,JSON.stringify({code:room.code}));else sessionStorage.removeItem(ROOM);}catch{}};
  const err=m=>{if(el('onlineError'))el('onlineError').textContent=m||'';};
  async function authRequest(path,body,access){
    const res=await fetch(AUTH+path,{method:'POST',headers:{'Content-Type':'application/json',apikey:PUBLISHABLE,...(access?{Authorization:'Bearer '+access}:{})},body:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
    const data=await res.json().catch(()=>({}));
    if(!res.ok)throw Error(data.error_description||data.msg||'Nie udało się zalogować. Sprawdź dane.');
    return data;
  }
  let refreshJob=null;
  function setSession(data){session={access_token:data.access_token,refresh_token:data.refresh_token,expires_at:data.expires_at||Math.floor(Date.now()/1000)+(data.expires_in||3600),id:data.user?.id||session?.id,nickname:data.user?.user_metadata?.nickname||session?.nickname||'Gracz'};persist();window.csquizSetAccount(session);}
  async function getAccess(){
    if(!session)throw Error('Zaloguj się.');
    if(session.expires_at>Date.now()/1000+60)return session.access_token;
    if(!refreshJob)refreshJob=authRequest('/token?grant_type=refresh_token',{refresh_token:session.refresh_token}).then(d=>{setSession(d);return session.access_token}).catch(e=>{session=null;room=null;stats=null;persist();window.csquizSetAccount(null);render(true);throw Error('Sesja wygasła. Zaloguj się ponownie.')}).finally(()=>refreshJob=null);
    return refreshJob;
  }
  async function rpc(action,extra={}) {
    const headers={'Content-Type':'application/json','apikey':PUBLISHABLE};
    if(action!=='signup')headers.Authorization='Bearer '+await getAccess();
    const response=await fetch(ENDPOINT,{method:'POST',headers,body:JSON.stringify({action,...extra}),signal:AbortSignal.timeout(15000)});
    let data;try{data=await response.json()}catch{throw Error('Nie udało się połączyć z serwerem.')}
    if(!response.ok||data?.error)throw Error(data?.error||'Błąd serwera.');
    return data;
  }
  async function login(email,password){const data=await authRequest('/token?grant_type=password',{email,password});room=null;setSession(data);await refreshStats();room=await rpc('resume');persist();render(true);}
  let createAccount=false;
  async function logout(){if(room?.status==='active'||room?.status==='waiting'){if(!confirm('Wylogowanie zakończy aktywny pokój. Kontynuować?'))return;await rpc('leave',{room_code:room.code});}try{if(session)await authRequest('/logout',{},await getAccess())}catch{}session=null;room=null;stats=null;persist();window.csquizSetAccount(null);render(true);}
  async function perform(fn){if(busy)return;busy=true;err('');try{await fn()}catch(e){err(e.message||'Nie udało się połączyć z serwerem.')}finally{busy=false;}}
  async function refreshStats(){if(!session)return;try{stats=await rpc('profile');if(active)renderSide()}catch(e){err(e.message)}}
  function renderSide(){
    if(!stats){side.innerHTML='<section class="card"><h3>Ranking online</h3><p class="smallnote">Połącz się z serwerem, aby zobaczyć wyniki.</p></section>';return;}
    const entries=stats.leaderboard||[];
    side.innerHTML='<section class="card"><div class="rowbetween"><h3>Twoje 1 VS 1</h3><span class="tag">ONLINE</span></div><div class="statgrid"><div class="stat"><span class="fire">🔥</span><strong>'+stats.streak+'</strong><small>Aktualna seria</small></div><div class="stat"><span class="fire">🏆</span><strong>'+stats.best+'</strong><small>Najlepsza seria</small></div></div><div class="record"><span>Wygrane</span><b>'+stats.wins+'</b></div><div class="record"><span>Przegrane</span><b>'+stats.losses+'</b></div><div class="record"><span>Remisy</span><b>'+stats.draws+'</b></div></section><section class="card"><h3>Ranking online</h3>'+(entries.length?entries.map((p,i)=>'<div class="leader"><span class="rank">#'+(i+1)+'</span><b>'+escape(p.nickname)+'</b><strong>'+p.best+' 🔥</strong></div>').join(''):'<p class="smallnote">Zagraj pierwszy pojedynek! Ranking jest pusty.</p>')+'<p class="smallnote">Ranking serii z zakończonych pojedynków na serwerze. To tryb towarzyski, nie system antycheat.</p></section>';
  }
  function lobby(){
    currentView='lobby';
    panel.innerHTML='<div class="online-header"><div><h2 style="margin:0">Multiplayer 1 VS 1</h2><p class="sub" style="margin:5px 0">Zaproś znajomego. Pierwszy, kto odgadnie zawodnika, wygrywa.</p></div><span class="tag"><span class="online-pulse"></span>ONLINE</span></div><div class="online-box">'+(session?'<h3>Witaj, '+escape(session.nickname)+'</h3><p class="smallnote">Zalogowano na Twoje konto.</p><button class="secondary" id="logoutBtn">Wyloguj się</button>':'<h3>'+(createAccount?'Utwórz konto':'Zaloguj się')+'</h3><form id="accountForm" style="display:grid;gap:12px">'+(createAccount?'<input class="online-input" id="onlineNick" maxlength="24" minlength="2" placeholder="Twój nick" required autocomplete="nickname">':'')+'<input class="online-input" id="onlineEmail" type="email" placeholder="Adres e-mail" required autocomplete="email"><input class="online-input" id="onlinePassword" type="password" minlength="8" maxlength="72" placeholder="Hasło (min. 8 znaków)" required autocomplete="'+(createAccount?'new-password':'current-password')+'"><button class="primary" type="submit">'+(createAccount?'UTWÓRZ KONTO':'ZALOGUJ SIĘ')+'</button></form><p class="smallnote">'+(createAccount?'Na razie adres e-mail nie jest weryfikowany. Użyj własnego adresu i unikalnego hasła.':'Nie masz jeszcze konta?')+'</p><button class="secondary" id="toggleAccount">'+(createAccount?'Mam już konto':'Zarejestruj się')+'</button>')+'</div>'+(session?'<div class="online-box"><h3>Utwórz pokój</h3><p class="smallnote">Wyślij kod znajomemu, aby zacząć wspólną rundę.</p><button class="primary" id="createRoom" style="width:100%">UTWÓRZ POKÓJ</button></div><div class="online-box"><h3>Dołącz do pokoju</h3><div class="online-actions"><input class="online-input" id="joinCode" placeholder="8-znakowy kod" maxlength="8" autocomplete="off" style="text-transform:uppercase"><button class="secondary" id="joinRoom">DOŁĄCZ</button></div></div>':'')+'<p class="online-error" id="onlineError" role="status"></p>';
    if(!session){el('toggleAccount').onclick=()=>{createAccount=!createAccount;lobby()};el('accountForm').onsubmit=e=>{e.preventDefault();perform(async()=>{const email=el('onlineEmail').value.trim(),password=el('onlinePassword').value;if(createAccount){const nickname=el('onlineNick').value.trim();await rpc('signup',{email,password,nickname})}await login(email,password)})};}
    else{el('logoutBtn').onclick=()=>perform(logout);el('createRoom').onclick=()=>perform(async()=>{room=await rpc('resume')||await rpc('create');persist();render(true)});el('joinRoom').onclick=()=>perform(async()=>{const room_code=el('joinCode').value.trim().toUpperCase();if(!/^[A-F0-9]{8}$/.test(room_code))throw Error('Podaj poprawny kod pokoju.');room=await rpc('join',{room_code});persist();render(true)});el('joinCode').onkeydown=e=>{if(e.key==='Enter')el('joinRoom').click()};}
  }
  function tableRows(){return (room.guesses||[]).map(r=>'<tr>'+[r.nick,r.team,r.country,r.age==null?null:r.age+' '+r.age_direction,r.role,r.majors==null?null:r.majors+' '+r.majors_direction].map((v,i)=>'<td class="'+(['good','near','wrong'].includes(r.colors[i])?r.colors[i]:'unknown')+'">'+(i===2?flagHtml(v):escape(v??'—'))+'</td>').join('')+'</tr>').join('')}
  function clock(t){t=Math.max(0,Number(t)||0);return Math.floor(t/60)+':'+String(t%60).padStart(2,'0')}
  function match(){
    const view=room.status;
    currentView=view;
    if(view==='waiting'){
      panel.innerHTML='<div class="online-header"><h2 style="margin:0">Czekamy na rywala</h2><span class="tag"><span class="online-pulse"></span>POKÓJ AKTYWNY</span></div><div class="online-box"><p class="smallnote">Przekaż znajomemu kod pokoju:</p><div class="room-code">'+escape(room.code)+'</div><div class="online-actions"><button class="primary" id="copyCode">Kopiuj kod</button><button class="secondary" id="closeRoom">Zamknij pokój</button></div><p class="smallnote">Runda zacznie się automatycznie po dołączeniu drugiej osoby.</p></div><p class="online-error" id="onlineError" role="status"></p>';
      el('copyCode').onclick=async()=>{try{await navigator.clipboard.writeText(room.code);el('copyCode').textContent='Skopiowano!'}catch{err('Kod: '+room.code)}};el('closeRoom').onclick=leave;return;
    }
    const done=view==='finished'||view==='cancelled';
    panel.innerHTML='<div class="online-header"><h2 style="margin:0">Pojedynek 1 VS 1</h2><span class="tag">POKÓJ '+escape(room.code)+'</span></div><div class="match-header"><div class="opponent-card"><strong>'+escape(room.nickname||session.nickname)+'</strong><div id="myAttempts">0 / 8</div><span>Twoje próby</span></div><div class="versus">VS<div id="onlineTimer" class="online-timer">'+clock(room.remaining)+'</div></div><div class="opponent-card"><strong>'+escape(room.opponent||'Rywal')+'</strong><div id="theirAttempts">0 / 8</div><span>Próby rywala</span></div></div><div id="roundResult" class="hidden"></div><div id="onlineInputWrap"><label class="smallnote" for="onlineQuery">Wyszukaj gracza</label><input id="onlineQuery" class="online-input" placeholder="Wpisz nick zawodnika..." autocomplete="off"><div id="onlineSuggestions" class="online-suggest" role="listbox"></div></div><div id="onlinePips" class="attempts"></div><div class="tablewrap"><table class="table"><thead><tr><th>Zawodnik</th><th>Drużyna</th><th>Kraj</th><th>Wiek</th><th>Rola</th><th>Majory</th></tr></thead><tbody id="onlineGuesses"></tbody></table></div><div class="legend"><span><i style="background:#11543a"></i> Zgadza się</span><span><i style="background:#624a20"></i> Blisko</span><span><i style="background:#623741"></i> Nie pasuje</span></div><div class="online-actions"><button class="secondary" id="leaveBtn">'+(done?'Powrót do lobby':'Opuść pojedynek')+'</button></div><p class="online-error" id="onlineError" role="status"></p>';
    el('leaveBtn').onclick=done?()=>{room=null;persist();render(true);refreshStats()}:leave;
    el('onlineQuery').oninput=search;el('onlineQuery').onfocus=search;el('onlineQuery').onkeydown=e=>{if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();suggestionsIndex=Math.max(0,Math.min(matched.length-1,suggestionsIndex+(e.key==='ArrowDown'?1:-1)));[...el('onlineSuggestions').children].forEach((b,i)=>b.classList.toggle('chosen',i===suggestionsIndex));el('onlineSuggestions').children[suggestionsIndex]?.scrollIntoView({block:'nearest'});}if(e.key==='Enter'&&matched[suggestionsIndex]){e.preventDefault();sendGuess(matched[suggestionsIndex].nick)}if(e.key==='Escape')el('onlineSuggestions').replaceChildren()};
    updateMatch();
  }
  function updateMatch(){
    if(!el('onlineGuesses'))return;
    const count=room.guesses?.length||0,done=room.status!=='active',exhausted=count>=room.limit;
    el('myAttempts').textContent=count+' / '+room.limit;el('theirAttempts').textContent=room.opponentGuesses+' / '+room.limit;el('onlineTimer').textContent=done?'—':clock(room.remaining);
    el('onlineGuesses').innerHTML=tableRows();el('onlinePips').innerHTML=Array.from({length:room.limit},(_,i)=>'<span class="pip '+(i<count?(room.result==='win'&&i===count-1&&room.guesses[i].colors[0]==='good'?'good':'bad'):'')+'"></span>').join('')+'<b>'+count+' / '+room.limit+' prób</b>';
    el('onlineInputWrap').classList.toggle('hidden',done||exhausted);let result=el('roundResult');
    if(done||exhausted){result.className='online-banner '+(room.result==='win'?'good':'');const head=done?(room.result==='win'?'WYGRANA! 🔥':room.result==='lose'?'PRZEGRANA':room.result==='draw'?'REMIS':'POKÓJ ZAMKNIĘTY'):'Wykorzystano 8 prób';result.innerHTML='<h3>'+head+'</h3><p>'+(done&&room.answer?'Zawodnik: '+flagHtml(room.answer.country)+' '+escape(room.answer.nick+' — '+room.answer.name):done?'Wróć do lobby, aby zagrać ponownie.':'Czekamy na zakończenie rundy przez rywala.')+'</p>'}
    else result.className='hidden';
  }
  function render(force=false){if(!active)return;renderSide();if(!session||!room){if(force||currentView!=='lobby')lobby();return}if(!room.status){if(force)panel.innerHTML='<h2>Wznawianie pokoju…</h2><p class="online-error" id="onlineError"></p>';return}if(force||currentView!==room.status)match();else if(room.status==='active')updateMatch();}
  async function sendGuess(nick){return perform(async()=>{if(!room||room.status!=='active')return;room=await rpc('guess',{room_code:room.code,guess:nick});persist();render();if(el('onlineQuery')){el('onlineQuery').value='';el('onlineSuggestions').replaceChildren();if(room.status==='active')el('onlineQuery').focus()}if(room.status==='finished')await refreshStats()})}
  function search(){
    if(!room||room.status!=='active')return;const q=el('onlineQuery').value.trim().toLowerCase(),used=new Set((room.guesses||[]).map(x=>x.nick));
    matched=players.filter(p=>!used.has(p.nick)&&(p.nick.toLowerCase().includes(q)||p.name.toLowerCase().includes(q))).sort((a,b)=>Number(!a.nick.toLowerCase().startsWith(q))-Number(!b.nick.toLowerCase().startsWith(q))).slice(0,10);suggestionsIndex=0;
    el('onlineSuggestions').replaceChildren();matched.forEach((p,i)=>{const b=document.createElement('button');b.className='player'+(i===0?' chosen':'');b.setAttribute('role','option');b.innerHTML='<span class="flag">'+flagHtml(p.country)+'</span><span><b>'+escape(p.nick)+'</b><small>'+escape(p.name)+'</small></span>';b.onclick=()=>sendGuess(p.nick);el('onlineSuggestions').append(b)});
  }
  function leave(){perform(async()=>{if(room&&room.status==='active'&&!confirm('Opuścić pojedynek? Rywal wygra walkowerem.'))return;if(room?.status==='active'||room?.status==='waiting')await rpc('leave',{room_code:room.code});room=null;persist();render(true);await refreshStats()})}
  async function poll(){if(!active||!session||!room||busy||polling||['finished','cancelled'].includes(room.status))return;polling=true;try{const before=room.status;const next=await rpc('state',{room_code:room.code});if(!active||!room||room.code!==next.code||busy||(['finished','cancelled'].includes(room.status)&&!['finished','cancelled'].includes(next.status))||(room.guesses?.length||0)>(next.guesses?.length||0))return;room=next;persist();render();if(before!==room.status&&room.status==='finished')await refreshStats();err('')}catch(e){if(!room?.status){room=null;persist();render(true)}err(e.message)}finally{polling=false}}
  if(session?.access_token)window.csquizSetAccount(session);else {session=null;room=null;persist();}
  window.csquizOnline={open(){active=true;document.querySelectorAll('.mode').forEach(b=>b.classList.toggle('active',b.dataset.mode==='online'));el('localGame').classList.add('hidden');el('localSide').classList.add('hidden');panel.classList.remove('hidden');side.classList.remove('hidden');render(true);refreshStats();if(session&&!room)perform(async()=>{room=await rpc('resume');persist();render(true)});else poll();clearInterval(interval);interval=setInterval(poll,1600)},close(){active=false;clearInterval(interval);panel.classList.add('hidden');side.classList.add('hidden');el('localGame').classList.remove('hidden');el('localSide').classList.remove('hidden')}};
})();
