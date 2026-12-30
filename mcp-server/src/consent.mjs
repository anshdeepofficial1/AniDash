// AniDash Cloudflare Worker OAuth 2.1 Consent Page (v2.0 — Granular Read/Write Checkboxes)
const esc = (value) =>
  String(value).replace(/[&<>"']/g, (c) =>
    ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c],
  );

export function consentPage({ clientName, redirectUri, scopeItems, scopeLabels, ticket }, env) {
  const supaOrigin = (env.SUPABASE_URL || '').replace(/\/+$/, '');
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
  const renderRows = items
    .map((item) => {
      const checked = item.isWrite ? '' : ' checked';
      const badge = item.isWrite ? '<span class="badge write">WRITE</span>' : '<span class="badge read">READ</span>';
      return `<label class="scope"><input type="checkbox" class="scope-box" value="${esc(item.scope)}"${checked}><span>${badge} ${esc(item.label)}</span></label>`;
    })
    .join('');

  const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Connect to AniDash</title>
<style nonce="${nonce}">
*{box-sizing:border-box}body{margin:0;background:#090b0e;color:#f3f5f8;font:15px/1.5 system-ui;display:grid;min-height:100svh;place-items:center;padding:20px}
main{max-width:500px;width:100%;background:#12151b;border:1px solid rgba(255,255,255,.1);padding:clamp(20px,5vw,32px);border-radius:26px;overflow-wrap:anywhere}
h1{font-size:1.55rem;line-height:1.2;margin:.35rem 0}strong{color:#a7f0ba}p,small{color:#9ca5b4}
label.field{display:block;margin:12px 0;color:#cbd2dd}
input[type=email],input[type=password],button{font:inherit;border-radius:14px;padding:12px;width:100%;border:1px solid rgba(255,255,255,.18);color:inherit;background:#1a1e26}
.scopes{margin:14px 0;padding:10px 12px;border-radius:16px;background:#1a1e26;border:1px solid rgba(255,255,255,.08)}
label.scope{display:flex;gap:10px;align-items:flex-start;margin:8px 0;cursor:pointer;font-size:13.5px;color:#e5e9f0}
label.scope input{width:auto;margin-top:3px;accent-color:#a7f0ba}
.badge{display:inline-block;padding:1px 6px;border-radius:999px;font-size:10px;font-weight:800;letter-spacing:.04em;margin-right:4px}
.badge.read{background:rgba(167,240,186,.16);color:#a7f0ba}
.badge.write{background:rgba(255,196,120,.2);color:#ffc478}
button{cursor:pointer;margin-top:8px;font-weight:650}button[type=submit],#allow{background:#a7f0ba;color:#0b2618;border:none}button:disabled{opacity:.55}#msg{color:#ffb4a2;margin-top:10px;font-size:13.5px}
</style><main><strong>AniDash · AI Connect</strong>
<h1>Connect ${esc(clientName)}?</h1><small>Return to ${esc(dest.origin)}</small>
<p>Choose exact permissions to grant. Write permissions are unchecked by default and require your explicit approval.</p>
<div class="scopes">${renderRows}</div>
<form id="login" method="post" action="/oauth/authorize">
<label class="field">AniDash email<input type="email" autocomplete="username" required id="email"></label>
<label class="field">Password<input type="password" autocomplete="current-password" required id="pw"></label>
<button type="submit">Sign in to review</button></form>
<section id="review" hidden><p id="identity"></p><button type="button" id="allow">Allow selected permissions</button></section>
<button id="cancel" type="button">Deny access</button><div id="msg" role="alert"></div>
<noscript>JavaScript is required for secure sign-in.</noscript></main>
<script nonce="${nonce}">
'use strict';
const el=id=>document.getElementById(id);
let token='',busy=false;
function lock(on){busy=on;document.querySelectorAll('button').forEach(b=>b.disabled=on)}
function selectedScopes(){return [...document.querySelectorAll('.scope-box:checked')].map(x=>x.value).filter(Boolean)}
el('login').onsubmit=async e=>{
  e.preventDefault();if(busy)return;lock(true);el('msg').textContent='';
  try{
    const response=await fetch('${supaOrigin}/auth/v1/token?grant_type=password',{
      method:'POST',credentials:'omit',redirect:'error',cache:'no-store',
      headers:{apikey:'${pubKey}','Content-Type':'application/json'},
      body:JSON.stringify({email:el('email').value.trim(),password:el('pw').value})});
    if(!response.ok)throw Error();
    const data=await response.json();
    if(!data.access_token||!data.user?.email)throw Error();
    token=data.access_token;
    el('identity').textContent='Signed in as '+data.user.email+'. Review checked permissions above. You can revoke access anytime in AniDash.';
    el('login').hidden=true;el('review').hidden=false;
  }catch{el('msg').textContent='Sign-in failed. Check your email and password.'}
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
  }catch{token='';el('review').hidden=true;el('login').hidden=false;el('msg').textContent='Could not complete authorization. Restart from your assistant app.';lock(false)}
}
el('allow').onclick=()=>decide(true);
el('cancel').onclick=()=>decide(false);
window.addEventListener('pagehide',()=>{token='';el('pw').value='';el('login').hidden=false;el('review').hidden=true;el('identity').textContent=''});
</script></html>`;

  return new Response(html, {
    headers: {
      'Content-Type': 'text/html; charset=utf-8',
      'Cache-Control': 'no-store',
      'Referrer-Policy': 'no-referrer',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Permissions-Policy': 'camera=(), microphone=(), geolocation=()',
      'Content-Security-Policy': `default-src 'none'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; connect-src 'self' ${supaOrigin}; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'`,
    },
  });
}
