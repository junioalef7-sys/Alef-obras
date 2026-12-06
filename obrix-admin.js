(()=>{ 'use strict';
const CONFIG_URL='https://gnvclctqnwxnjxydzhwc.supabase.co/functions/v1/obrix-public-config';
const OFFICIAL_REF='gnvclctqnwxnjxydzhwc';
const OFFICIAL_HOSTS=new Set(['alef-obras-obrix3.vercel.app','alef-obras.vercel.app','obrix.junioalef7.workers.dev','junioalef7-sys.github.io']);
function ehAmbienteNaoOficial(){const host=String(window.location?.hostname||'').toLowerCase();return !OFFICIAL_HOSTS.has(host)}
function urlConfigSegura(){
  if(!ehAmbienteNaoOficial())return {url:CONFIG_URL,ref:OFFICIAL_REF};
  const ref=String(window.__OBRIX_HML_PROJECT_REF||'').trim().toLowerCase();
  if(!/^[a-z]{20}$/.test(ref)||ref===OFFICIAL_REF)throw new Error('Painel bloqueado fora do domínio oficial: configure um Supabase de homologação isolado.');
  return {url:'https://'+ref+'.supabase.co/functions/v1/obrix-public-config',ref};
}
function validarConfigAmbiente(cfg,ref){
  if(!cfg?.url||!cfg?.publishableKey)throw new Error('Configuração do OBRIX indisponível.');
  let hostname;try{hostname=new URL(cfg.url).hostname}catch(_){throw new Error('URL do Supabase inválida.')}
  if(ehAmbienteNaoOficial()&&hostname!==ref+'.supabase.co')throw new Error('Painel bloqueado: configuração aponta para outro banco de dados.');
  return cfg;
}
let sb=null;
const $=id=>document.getElementById(id);
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const brl=v=>Number(v||0).toLocaleString('pt-BR',{style:'currency',currency:'BRL'});
const dt=v=>{if(!v)return '—';const d=new Date(v);return Number.isNaN(d.getTime())?'—':d.toLocaleDateString('pt-BR')};
const dtHora=v=>{if(!v)return '—';const d=new Date(v);return Number.isNaN(d.getTime())?'—':d.toLocaleString('pt-BR')};
function msgLogin(t=''){const b=$('adminLoginErro');b.textContent=t;b.classList.toggle('hidden',!t)}
function msgApp(t=''){const b=$('adminErro');b.textContent=t;b.classList.toggle('hidden',!t)}
function tela(nome){$('adminLogin').classList.add('hidden');$('adminNegado').classList.add('hidden');$('adminApp').classList.add('hidden');$(nome).classList.remove('hidden')}
async function init(){if(sb)return sb;const {url,ref}=urlConfigSegura();const r=await fetch(url,{cache:'no-store'});const cfg=await r.json();if(!r.ok)throw new Error('Configuração do OBRIX indisponível.');validarConfigAmbiente(cfg,ref);sb=window.supabase.createClient(cfg.url,cfg.publishableKey,{auth:{persistSession:true,autoRefreshToken:true,detectSessionInUrl:true}});return sb}
async function entrar(){const btn=$('adminEntrar');msgLogin('');try{btn.disabled=true;btn.textContent='Entrando...';const c=await init();const email=$('adminEmail').value.trim(),password=$('adminSenha').value;if(!email||!password)throw new Error('Informe e-mail e senha.');const {error}=await c.auth.signInWithPassword({email,password});if(error)throw new Error(traduzErro(error.message));await abrir()}catch(e){msgLogin(e?.message||'Não foi possível entrar.')}finally{btn.disabled=false;btn.textContent='Entrar'}}
async function sair(){try{const c=await init();await c.auth.signOut()}catch(_){}tela('adminLogin');msgLogin('')}
function traduzErro(m){const s=String(m||'').toLowerCase();if(s.includes('invalid login credentials'))return 'E-mail ou senha incorretos.';if(s.includes('email not confirmed'))return 'Confirme seu e-mail antes de entrar.';if(s.includes('network')||s.includes('fetch'))return 'Falha de conexão. Verifique a internet e tente novamente.';return 'Não foi possível concluir o acesso. Tente novamente.'}
function isoDate(d){const y=d.getFullYear(),m=String(d.getMonth()+1).padStart(2,'0'),day=String(d.getDate()).padStart(2,'0');return `${y}-${m}-${day}`}
function setPeriodo(v){if(v==='personalizado')return;const fim=new Date(),ini=new Date(fim);if(v==='todos'){$('fInicio').value='';$('fFim').value='';return}ini.setDate(ini.getDate()-Number(v)+1);$('fInicio').value=isoDate(ini);$('fFim').value=isoDate(fim)}
function filtros(){return {inicio:$('fInicio').value||null,fim:$('fFim').value||null,busca:$('fBusca').value.trim(),status:$('fStatus').value}}
function badge(texto,tipo='neutral'){return `<span class="badge ${tipo}">${esc(texto)}</span>`}
function testeHtml(c){if(c.em_teste)return badge(`${c.dias_teste_restantes} dia${c.dias_teste_restantes===1?'':'s'} restante${c.dias_teste_restantes===1?'':'s'}`,'info');const a=c.assinatura;if(a?.status==='teste')return badge('Teste encerrado','warn');return badge('Fora de teste','neutral')}
function pagamentoHtml(c){const s=c.pagamento_situacao;if(s==='em_dia')return badge('Em dia','ok');if(s==='teste')return badge('Não exigido — teste','info');if(s==='pendente')return badge('Pendente','warn');if(s==='vencido')return badge('Vencido','bad');return badge('Sem pagamento','neutral')}
function acessoHtml(c){if(c.acesso==='completo')return badge('Tudo liberado','ok');return `${badge('Modo limitado','bad')}<div class="blocked">1 obra + 1 funcionário; demais recursos restritos</div>`}
function planoHtml(c){const a=c.assinatura;if(!a)return badge('Sem assinatura','neutral');const nome=a.plano==='anual'?'Anual':a.plano==='mensal'?'Mensal':String(a.plano||'—');const fim=a.periodo_fim?`<div class="sub">até ${dt(a.periodo_fim)}</div>`:'';return `${badge(nome,a.status==='ativo'?'ok':a.status==='teste'?'info':'neutral')}${fim}`}
function ultimoPgHtml(c){const p=c.ultimo_pagamento_aprovado||c.ultimo_pagamento;if(!p)return '<span class="muted">Nenhum</span>';const quando=p.aprovado_em||p.criado_em;return `<div class="name">${p.valor!=null?brl(p.valor):'—'}</div><div class="sub">${esc(p.provedor||'')} ${p.metodo?'· '+esc(p.metodo):''}</div><div class="sub">${dt(quando)}</div>`}
function render(data){const r=data.resumo||{};$('kContas').textContent=r.contas_total??0;$('kNovos').textContent=r.novos_usuarios_periodo??0;$('kTeste').textContent=r.em_teste??0;$('kAtivos').textContent=r.assinaturas_ativas??0;$('kPendentes').textContent=(Number(r.pagamento_pendente||0)+Number(r.pagamento_vencido||0));$('kLimitado').textContent=r.modo_limitado??0;
const contas=data.contas||[];$('adminContagem').textContent=`${contas.length} conta${contas.length===1?'':'s'}`;$('adminAtualizado').textContent=`Atualizado em ${dtHora(data.gerado_em)}`;$('adminEmpty').classList.toggle('hidden',contas.length>0);
$('adminRows').innerHTML=contas.map(c=>{const u=c.usuario_principal||{};return `<tr><td data-label="Empresa / usuário"><div class="name">${esc(c.empresa_nome||'Sem nome')}</div><div class="sub">${esc(u.nome||'Usuário não informado')}</div><div class="sub">${esc(u.email||'')}</div></td><td data-label="Cadastro">${dt(c.cadastrado_em)}</td><td data-label="Teste">${testeHtml(c)}</td><td data-label="Plano">${planoHtml(c)}</td><td data-label="Pagamento">${pagamentoHtml(c)}</td><td data-label="Último pagamento">${ultimoPgHtml(c)}</td><td data-label="Acesso">${acessoHtml(c)}</td></tr>`}).join('')}
async function carregar(){const btn=$('adminAtualizar');msgApp('');try{btn.disabled=true;btn.textContent='Atualizando...';const c=await init();const {data,error}=await c.functions.invoke('obrix-admin-dashboard',{body:filtros()});if(error){if(error.context?.status===403){tela('adminNegado');return}throw error}if(data?.error){if(String(data.error).includes('permissão')){tela('adminNegado');return}throw new Error(data.error)}render(data)}catch(e){msgApp(e?.message||'Não foi possível carregar o painel.')}finally{btn.disabled=false;btn.textContent='Atualizar'}}
async function abrir(){try{const c=await init();const {data:{session}}=await c.auth.getSession();if(!session){tela('adminLogin');return}tela('adminApp');setPeriodo($('fPeriodo').value);await carregar()}catch(e){tela('adminLogin');msgLogin(e?.message||'Não foi possível abrir o painel.')}}
function limpar(){$('fPeriodo').value='30';setPeriodo('30');$('fStatus').value='todos';$('fBusca').value='';carregar()}
function bind(){$('adminEntrar').onclick=entrar;$('adminSenha').addEventListener('keydown',e=>{if(e.key==='Enter')entrar()});$('adminSair').onclick=sair;$('adminNegadoSair').onclick=sair;$('adminAtualizar').onclick=carregar;$('fAplicar').onclick=carregar;$('fLimpar').onclick=limpar;$('fPeriodo').onchange=e=>{setPeriodo(e.target.value)};$('fInicio').onchange=()=>{$('fPeriodo').value='personalizado'};$('fFim').onchange=()=>{$('fPeriodo').value='personalizado'};}
if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',async()=>{bind();await abrir()},{once:true});else{bind();abrir()}
})();
