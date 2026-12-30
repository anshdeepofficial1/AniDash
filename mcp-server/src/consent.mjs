// AniDash Cloudflare Worker OAuth 2.1 Consent Page (v2.0 — Granular Read/Write Checkboxes)
const esc = (value) =>
  String(value).replace(/[&<>"']/g, (c) =>
    ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c],
  );

const stripTrailingSlashes = (value) => {
  const s = String(value || '');
  let end = s.length;
  while (end > 0 && s.charCodeAt(end - 1) === 47) end--;
  return s.slice(0, end);
};

export function consentPage({ clientName, redirectUri, scopeItems, scopeLabels, ticket }, env) {
  const supaOrigin = stripTrailingSlashes(env.SUPABASE_URL || '');
  const pubKey = env.SUPABASE_PUBLISHABLE_KEY || env.SUPABASE_ANON_KEY || '';
  const items =
    Array.isArray(scopeItems) && scopeItems.length > 0
      ? scopeItems
      : Array.isArray(scopeLabels)
        ? scopeLabels.map((label) => ({ scope: '', label, isWrite: false }))
        : [];

  if (
    !supaOrigin.startsWith('https://') ||
    !pubKey ||
    !/^[A-Za-z0-9_-]{32,256}$/.test(ticket || '') ||
    !clientName ||
    items.length === 0
  ) {
    return new Response('Invalid or expired authorization request.', { status: 400 });
  }
  let dest;
  try {
    dest = new URL(redirectUri);
  } catch {
    return new Response('Invalid callback.', { status: 400 });
  }
  if (
    dest.protocol !== 'https:' ||
    dest.username ||
    dest.password ||
    dest.hash ||
    ['code', 'error', 'state', 'iss'].some((k) => dest.searchParams.has(k))
  ) {
    return new Response('Invalid callback.', { status: 400 });
  }
  const nonce = crypto.randomUUID().replaceAll('-', '');
  const renderRows = (list) => list.map((item) => {
    const requested = item.requested !== false;
    const checked = requested && !item.isWrite ? ' checked' : '';
    const disabled = !requested || item.isWrite ? ' disabled' : '';
    const badge = item.isWrite ? '<span class="badge write">WRITE</span>' : '<span class="badge read">READ</span>';
    return `<label class="scope"><input type="checkbox" class="scope-box" value="${esc(item.scope)}" data-requested="${requested}"${checked}${disabled}><span>${badge} ${esc(item.label)}<small class="scope-note">${!requested ? 'Not requested by this assistant' : item.isWrite ? 'Sign in to review' : ''}</small></span></label>`;
  }).join('');
  const readRows = renderRows(items.filter(item => !item.isWrite && item.scope !== 'offline_access'));
  const writeRows = renderRows(items.filter(item => item.isWrite));
  const offlineRows = renderRows(items.filter(item => item.scope === 'offline_access'));

  const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Connect to AniDash</title>
<style nonce="${nonce}">
:root{color-scheme:dark;--bg:#101119;--panel:#191b28;--surface:#25263a;--text:#f5f3fc;--muted:#b8bbcf;--line:#38394e;--accent:#c4b5fd;--mint:#b5eadb}
*{box-sizing:border-box}body{margin:0;background:radial-gradient(ellipse at 85% 0%,#32294d,transparent 48%),var(--bg);color:var(--text);font:15px/1.55 system-ui,-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif;min-height:100svh;padding:24px 16px}
main{max-width:570px;margin:auto;width:100%;background:var(--panel);border:1px solid var(--line);padding:clamp(21px,5vw,35px);border-radius:34px;overflow-wrap:anywhere;box-shadow:0 25px 85px #0004}
.brand{display:flex;gap:12px;align-items:center;font-weight:750;font-size:18px;letter-spacing:-.035em}.brand img{width:44px;height:44px;border-radius:14px}.brand small{display:block;font-size:11px;font-weight:600;letter-spacing:.035em;color:var(--muted)}h1{font-size:clamp(1.85rem,6vw,2.55rem);line-height:1.06;letter-spacing:-.055em;margin:24px 0 8px}p,small{color:var(--muted)}p{margin:10px 0 16px}
label.field{display:block;margin:12px 0;color:var(--text);font-size:14px;font-weight:600}
input[type=email],input[type=password],button{font:inherit;border-radius:18px;padding:12px 15px;width:100%;border:1px solid var(--line);color:inherit;background:var(--surface)}
input:focus-visible,button:focus-visible,a:focus-visible{outline:2px solid var(--accent);outline-offset:3px}
.scope-group{margin:16px 0;padding:16px;border-radius:23px;background:#202232;border:1px solid var(--line)}.scope-group h2{margin:0 0 4px;font-size:17px;letter-spacing:-.035em}.scope-group>p{font-size:12px;margin:3px 0 12px}
.write-group{background:#292637;border-color:#55496d}
label.scope{display:flex;gap:10px;align-items:flex-start;padding:9px 0;cursor:pointer;font-size:13.5px;color:var(--text);border-top:1px solid #ffffff0b}label.scope input{width:18px;height:18px;flex:none;margin:2px 0 0;accent-color:var(--accent)}label.scope:has(input:disabled){opacity:.62;cursor:default}
.scope-note{display:block;margin-top:3px;font-size:11px}.scope-note:empty{display:none}
.badge{display:inline-block;padding:2px 7px;border-radius:999px;font-size:10px;font-weight:800;letter-spacing:.04em;margin-right:4px}.badge.read{background:#b5eadb20;color:var(--mint)}.badge.write{background:#c4b5fd25;color:#dacbff}
button{cursor:pointer;margin-top:9px;font-weight:700;min-height:48px;border-radius:100px;transition:background .15s}button[type=submit],#allow{background:var(--accent);color:#21183a;border:none}button[type=submit]:hover,#allow:hover{background:#ded4ff}button:disabled{opacity:.55;cursor:not-allowed}
#identity{padding:12px 15px;border-radius:18px;background:#b5eadb12;color:var(--mint)}#msg{color:#ffb4a2;margin-top:10px;font-size:13.5px}#cancel{background:transparent}.footer{display:flex;justify-content:center;gap:20px;font-size:12px;margin-top:20px}.footer a{color:var(--muted)}[hidden]{display:none!important}
@media(max-width:420px){body{padding:12px}main{padding:21px;border-radius:26px}.scope-group{padding:13px}}@media(prefers-reduced-motion:reduce){*{transition:none!important}}

/* Cinema edition, shared visual language with AniDash website. */
:root{--bg:#000000;--panel:#111111;--surface:#1b1b1e;--text:#fafafa;--muted:#a1a1aa;--line:#303035;--accent:#fafafa;--mint:#86e0c0}
body{background:radial-gradient(ellipse at 50% 0%,#33223e,transparent 45%),var(--bg);padding:40px 20px}
main{max-width:900px;border-radius:24px;padding:clamp(22px,5vw,44px)}
.brand img{border-radius:10px}h1{font-size:clamp(2rem,5vw,3.2rem);margin-top:30px;letter-spacing:-.06em}
.auth-layout{display:grid;grid-template-columns:minmax(0,.86fr) minmax(0,1.14fr);gap:24px;align-items:start;margin:24px 0}
.auth-panel{padding:22px;border:1px solid var(--line);background:#0a0a0a;border-radius:16px;position:sticky;top:20px}
.auth-panel h2{font-size:20px;margin:0 0 14px;letter-spacing:-.04em}
label.field{font-size:13px}input[type=email],input[type=password]{display:block;margin-top:7px;border-radius:10px;padding:13px 14px}
button{border-radius:11px}button[type=submit],#allow{color:#09090b;background:var(--accent)}button[type=submit]:hover,#allow:hover{background:#d4d4d8}
.scope-group{margin:0 0 12px;padding:18px;background:#0a0a0a;border-radius:14px}.scope-group:last-child{margin-bottom:0}.write-group{background:#17141a;border-color:#49404e}.badge{border-radius:5px}.badge.write{background:#fafafa1c;color:#ddd1ef}.badge.read{color:#a4e3d0}.scope-note{color:#bec8d4}
label.scope:has(input:disabled){opacity:.7}#identity{background:#24202a;color:#ddd1ef;border-radius:10px}#cancel{border-color:#45414a}
.footer{border-top:1px solid var(--line);padding-top:18px}#msg:empty{display:none}
@media(max-width:700px){body{padding:15px 10px}main{padding:20px;border-radius:20px}.auth-layout{grid-template-columns:1fr;gap:14px}.auth-panel{position:static;padding:16px}.scope-group{padding:15px}}
</style><main><div class="brand"><img src="https://anidashweb.vercel.app/assets/icon-192.png" alt=""><div>AniDash<small>AI Connect</small></div></div>
<h1>Connect ${esc(clientName)}?</h1><small>Return to ${esc(dest.origin)}</small>
<p>Sign in with your AniDash Cloud account, then choose what this assistant may access.</p>
<div class="auth-layout"><div class="auth-panel"><h2>Account access</h2><form id="login" method="post" action="/oauth/authorize">
<label class="field">AniDash email<input type="email" autocomplete="username" required id="email"></label>
<label class="field">Password<input type="password" autocomplete="current-password" required id="pw"></label>
<button type="submit">Sign in to review</button></form>
<section id="review" hidden><p id="identity"></p></section></div><div class="permissions-panel">
<div class="scope-group"><h2>Read permissions</h2><p>Allow the assistant to view selected anime data.</p>${readRows}</div>
<div class="scope-group write-group"><h2>Write permissions</h2><p>Optional, unchecked by default. Enable the matching permissions in AniDash → Settings → AI Connect and sync before allowing them here. If your assistant did not request write access, reconnect with the updated connector.</p>${writeRows}</div>
${offlineRows ? `<div class="scope-group"><h2>Stay connected</h2>${offlineRows}</div>` : ''}
</div></div><button type="button" id="allow" hidden>Allow selected permissions</button>
<button id="cancel" type="button">Deny access</button><div id="msg" role="alert"></div>
<div class="footer"><a href="https://anidashweb.vercel.app/privacy" target="_blank" rel="noopener noreferrer">Privacy</a><a href="https://anidashweb.vercel.app/terms" target="_blank" rel="noopener noreferrer">Terms</a></div>
<noscript>JavaScript is required for secure sign-in.</noscript></main>
<script nonce="${nonce}">
'use strict';
const el=id=>document.getElementById(id);
let token='',busy=false;
function lock(on){busy=on;document.querySelectorAll('button').forEach(b=>b.disabled=on)}
function selectedScopes(){return [...document.querySelectorAll('.scope-box:checked:not(:disabled)')].map(x=>x.value).filter(Boolean)}
el('login').onsubmit=async e=>{
  e.preventDefault();if(busy)return;lock(true);el('msg').textContent='';
  try{
    const response=await fetch('${supaOrigin}/auth/v1/token?grant_type=password',{
      method:'POST',credentials:'omit',redirect:'error',cache:'no-store',
      headers:{apikey:'${pubKey}','Content-Type':'application/json'},
      body:JSON.stringify({email:el('email').value.trim(),password:el('pw').value})});
    if(!response.ok)throw Error('Sign-in failed. Check your email and password.');
    const data=await response.json();
    if(!data.access_token||!data.user?.email)throw Error();
    token=data.access_token;
    const review=await fetch('/oauth/authorize',{method:'POST',credentials:'same-origin',cache:'no-store',redirect:'error',
      headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},
      body:JSON.stringify({action:'review',ticket:'${ticket}'})});
    const reviewData=await review.json();
    if(!review.ok){if(reviewData.error==='ai_connect_disabled')throw Error('AI Connect is disabled. Enable it in AniDash settings, sync and restart the connection.');throw Error('Could not load permissions. Restart the connection.')}
    const allowed=new Set(reviewData.allowed_scopes || []);
    document.querySelectorAll('.scope-box').forEach(box=>{
      const requested=box.dataset.requested==='true';
      box.disabled=!requested||!allowed.has(box.value);
      if(box.disabled)box.checked=false;
      box.closest('label').querySelector('.scope-note').textContent=!requested?'Not requested by this assistant':box.disabled?'Disabled in AniDash AI Connect settings':'';
    });
    el('identity').textContent='Signed in as '+data.user.email+'. Review checked permissions above. You can revoke access anytime in AniDash.';
    el('login').hidden=true;el('review').hidden=false;el('allow').hidden=false;
  }catch(err){token='';el('msg').textContent=err instanceof Error&&err.message?err.message:'Sign-in failed. Check your email and password.'}
  finally{el('pw').value='';lock(false)}
};
async function decide(approve){
  if(busy||(approve&&!token))return;
  const approved_scopes=selectedScopes();
  if(approve&&approved_scopes.length===0){el('msg').textContent='Select at least one permission or tap Deny access.';return}
  lock(true);
  try{
    const headers={'Content-Type':'application/json'};
    if(approve)headers.Authorization='Bearer '+token;
    const res=await fetch('/oauth/authorize',{method:'POST',credentials:'same-origin',redirect:'error',
      cache:'no-store',headers,body:JSON.stringify({ticket:'${ticket}',approve,approved_scopes})});
    if(!res.ok)throw Error();
    const result=await res.json();
    const target=new URL(${JSON.stringify(dest.href).replaceAll('<', '\\u003c')});
    if(approve){
      if(typeof result.code!=='string'||!result.code)throw Error();
      target.searchParams.set('code',result.code);
    }else target.searchParams.set('error','access_denied');
    if(typeof result.state==='string')target.searchParams.set('state',result.state);
    if(typeof result.iss==='string')target.searchParams.set('iss',result.iss);
    token='';location.replace(target.href);
  }catch{token='';el('review').hidden=true;el('allow').hidden=true;el('login').hidden=false;el('msg').textContent='Could not complete authorization. Restart from your assistant app.';lock(false)}
}
el('allow').onclick=()=>decide(true);
el('cancel').onclick=()=>decide(false);
window.addEventListener('pagehide',()=>{token='';el('pw').value='';el('login').hidden=false;el('review').hidden=true;el('allow').hidden=true;el('identity').textContent=''});
</script></html>`;

  return new Response(html, {
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
      'Content-Security-Policy': `default-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; connect-src 'self' ${supaOrigin}; img-src https://anidashweb.vercel.app; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'`,
    },
  });
}

