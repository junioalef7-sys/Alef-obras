(()=>{
'use strict';
if(window.__OBRIX_ADMIN_NOTIFICACOES)return;window.__OBRIX_ADMIN_NOTIFICACOES=true;
const CONFIG_URL='https://gnvclctqnwxnjxydzhwc.supabase.co/functions/v1/obrix-public-config';
const OFFICIAL_REF='gnvclctqnwxnjxydzhwc';
const OFFICIAL_HOSTS=new Set(['alef-obras-obrix3.vercel.app','alef-obras.vercel.app','obrix.junioalef7.workers.dev','junioalef7-sys.github.io']);
function ehAmbienteNaoOficial(){const host=String(window.location?.hostname||'').toLowerCase();return !OFFICIAL_HOSTS.has(host)}
function urlConfigSegura(){
  if(!ehAmbienteNaoOficial())return {url:CONFIG_URL,ref:OFFICIAL_REF};
  const ref=String(window.__OBRIX_HML_PROJECT_REF||'').trim().toLowerCase();
  if(!/^[a-z]{20}$/.test(ref)||ref===OFFICIAL_REF)throw new Error('Notificações bloqueadas fora do domínio oficial: configure um Supabase de homologação isolado.');
  return {url:'https://'+ref+'.supabase.co/functions/v1/obrix-public-config',ref};
}
function validarConfigAmbiente(cfg,ref){
  if(!cfg?.url||!cfg?.publishableKey)throw new Error('Configuração do OBRIX indisponível.');
  let hostname;try{hostname=new URL(cfg.url).hostname}catch(_){throw new Error('URL do Supabase inválida.')}
  if(ehAmbienteNaoOficial()&&hostname!==ref+'.supabase.co')throw new Error('Notificações bloqueadas: configuração aponta para outro banco de dados.');
  return cfg;
}
let sb=null;
const $=id=>document.getElementById(id);
async function client(){if(sb)return sb;const {url,ref}=urlConfigSegura();const r=await fetch(url,{cache:'no-store'}),cfg=await r.json();if(!r.ok)throw new Error('Configuração do OBRIX indisponível.');validarConfigAmbiente(cfg,ref);sb=window.supabase.createClient(cfg.url,cfg.publishableKey,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});return sb}
function status(text='',ok=true){const e=$('adminAvisoStatus');if(!e)return;e.textContent=text;e.className=text?'adminAvisoStatus '+(ok?'ok':'bad'):'adminAvisoStatus hidden'}
function ensure(){const app=$('adminApp'),table=app?.querySelector('.tableCard');if(!app||!table||$('adminAvisosCard'))return;const sec=document.createElement('section');sec.id='adminAvisosCard';sec.className='card adminAvisosCard';sec.innerHTML=`<div class="adminAvisosHead"><div><h2>Avisos aos usuários</h2><p>Envie uma notificação para todas as contas do OBRIX.</p></div></div><div class="adminAvisosGrid"><label>Título<input id="adminAvisoTitulo" maxlength="120" placeholder="Ex.: Nova atualização do OBRIX"></label><label>Mensagem<textarea id="adminAvisoMensagem" maxlength="1000" rows="4" placeholder="Escreva o aviso que aparecerá no sino de notificações..."></textarea></label><button type="button" class="btn" id="adminAvisoEnviar">Enviar para todos</button><div id="adminAvisoStatus" class="adminAvisoStatus hidden"></div></div>`;app.insertBefore(sec,table);$('adminAvisoEnviar').onclick=enviar;const st=document.createElement('style');st.textContent=`.adminAvisosCard{margin-bottom:16px}.adminAvisosHead h2{margin:0 0 5px;font-size:18px}.adminAvisosHead p{margin:0 0 12px;color:#64748b}.adminAvisosGrid{display:grid;grid-template-columns:1fr 1.6fr auto;gap:10px;align-items:end}.adminAvisosGrid label{font-size:12px;font-weight:900;color:#64748b}.adminAvisosGrid input,.adminAvisosGrid textarea{display:block;width:100%;margin-top:5px;border:1px solid #cbd5e1;border-radius:11px;padding:11px 12px;font:inherit;background:#fff;color:#0f172a}.adminAvisosGrid textarea{resize:vertical;min-height:76px}.adminAvisoStatus{grid-column:1/-1;padding:10px 12px;border-radius:10px;font-weight:800}.adminAvisoStatus.ok{background:#dcfce7;color:#166534}.adminAvisoStatus.bad{background:#fee2e2;color:#991b1b}@media(max-width:850px){.adminAvisosGrid{grid-template-columns:1fr}.adminAvisosGrid .btn{width:100%}}`;document.head.appendChild(st)}
async function enviar(){const btn=$('adminAvisoEnviar'),titulo=$('adminAvisoTitulo')?.value.trim()||'',mensagem=$('adminAvisoMensagem')?.value.trim()||'';status('');if(titulo.length<3)return status('Informe um título com pelo menos 3 caracteres.',false);if(mensagem.length<3)return status('Escreva a mensagem do aviso.',false);try{btn.disabled=true;btn.textContent='Enviando...';const c=await client();const {data,error}=await c.functions.invoke('obrix-admin-notificar',{body:{titulo,mensagem}});if(error)throw error;if(data?.error)throw new Error(data.error);status(`Aviso enviado para ${Number(data?.enviados||0)} usuário${Number(data?.enviados||0)===1?'':'s'}.`,true);$('adminAvisoTitulo').value='';$('adminAvisoMensagem').value=''}catch(e){status(e?.message||'Não foi possível enviar o aviso.',false)}finally{btn.disabled=false;btn.textContent='Enviar para todos'}}
function watch(){ensure()}if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',()=>setTimeout(watch,200),{once:true});else setTimeout(watch,200);setTimeout(watch,900);
})();