import { corsHeadersFor } from '../_shared/cors-hml.mjs'
import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import {createClient} from 'npm:@supabase/supabase-js@2.118.0'
const base='https://pix-h.api.efipay.com.br'
function env(k:string){const v=(Deno.env.get(k)||'').trim();if(!v)throw Error('Configuração indisponível');return v}
const cents=(v:unknown)=>{const s=String(v);if(!/^\d+(\.\d{1,2})?$/.test(s))throw Error('Valor inválido');const n=Math.round(Number(s)*100);if(!Number.isSafeInteger(n)||n<0)throw Error('Valor inválido');return n}
Deno.serve(async req=>{
  const cors = corsHeadersFor(req)
  if (!cors) return new Response('Origem não permitida', {
    status: 403, headers: { 'Vary': 'Origin', 'Cache-Control': 'no-store' },
  })
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors })
  const out = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
    status, headers: { ...cors, 'Content-Type': 'application/json; charset=utf-8' },
  })
 if(req.method!=='POST')return out({error:'Método não permitido'},405)
 if(Deno.env.get('SUPABASE_URL')!=='https://xavwkfgrnowmusbkbiea.supabase.co'||Deno.env.get('EFI_PIX_BASE_URL')!==base)return out({error:'Ambiente não autorizado'},503)
 const bearer=req.headers.get('Authorization')||''
 if(!/^Bearer \S+$/i.test(bearer))return out({error:'Sessão inválida'},401)
 let client:Deno.HttpClient|undefined
 try{
 const sb=createClient(env('SUPABASE_URL'),env('SUPABASE_ANON_KEY'),{global:{headers:{Authorization:bearer}},auth:{persistSession:false,autoRefreshToken:false}})
 const {data:u,error:ue}=await sb.auth.getUser()
 if(ue||!u.user)return out({error:'Sessão inválida'},401)
 const {data:ok,error:ae}=await sb.rpc('obrix_hml_admin_autorizado')
 if(ae||ok!==true)return out({error:'Acesso administrativo negado'},403)
 const b=await req.json()
 if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(b?.solicitacaoId||'')||!['solicitar','consultar'].includes(b?.acao))return out({error:'Solicitação inválida'},400)
 const {data,error}=await sb.rpc('obrix_hml_preparar_devolucao_pix',{p_id:b.solicitacaoId})
 const item=data?.[0]
 if(error||!item)return out({error:'Solicitação ou Pix de homologação não elegível'},409)
 const valor=cents(item.valor)
 const cert=(Deno.env.get('EFI_PIX_CERT_PEM')||'').trim().replace(/\\n/g,'\n')||new TextDecoder().decode(Uint8Array.from(atob(env('EFI_PIX_CERT_B64')),c=>c.charCodeAt(0)))
 client=Deno.createHttpClient({cert,key:env('EFI_PIX_KEY_PEM').replace(/\\n/g,'\n')})
 const t=await fetch(base+'/oauth/token',{method:'POST',client,redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:'Basic '+btoa(env('EFI_PIX_CLIENT_ID')+':'+env('EFI_PIX_CLIENT_SECRET')),'Content-Type':'application/json'},body:JSON.stringify({grant_type:'client_credentials'})})
 const tk=await t.json();if(!t.ok||!tk.access_token)return out({error:'Autenticação Efí indisponível'},502)
 const call=async(path:string,method='GET',body?:unknown)=>{const r=await fetch(base+path,{client,method,redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:'Bearer '+tk.access_token,'Content-Type':'application/json'},...(body?{body:JSON.stringify(body)}:{})});return {r,d:await r.json().catch(()=>({}))}}
 const pix='/v2/pix/'+encodeURIComponent(item.e2eid),path=pix+'/devolucao/'+encodeURIComponent(item.devolucao_id)
 const result=(d:any)=>{if(d.id!==item.devolucao_id||cents(d.valor)!==valor||!['DEVOLVIDO','EM_PROCESSAMENTO','NAO_REALIZADO'].includes(d.status))return out({error:'Resposta Efí divergente; revisão necessária'},409);return out({homologacao:true,devolucaoId:item.devolucao_id,status:d.status,valor:(valor/100).toFixed(2),aplicado:false})}
 const old=await call(path)
 if(old.r.ok)return result(old.d)
 if(b.acao==='consultar')return out({error:'Devolução ainda não confirmada'},409)
 if(![400,404].includes(old.r.status)||old.d?.nome!=='devolucao_nao_encontrada')return out({error:'Consulta inconclusiva; não foi enviada devolução'},409)
 const original=await call(pix)
 if(!original.r.ok||original.d?.endToEndId!==item.e2eid||cents(original.d.valor)!==valor)return out({error:'Pix original ou valor divergente'},409)
 if(original.d.devolucoes!=null&&!Array.isArray(original.d.devolucoes))return out({error:'Histórico de devoluções inválido'},409)
 if((original.d.devolucoes||[]).length)return out({error:'Pix já possui devolução; revisão necessária'},409)
 const ret=await call(path,'PUT',{valor:(valor/100).toFixed(2)})
 if(ret.r.ok)return result(ret.d)
 return out({error:'Envio não confirmado; consulte o mesmo identificador antes de repetir'},409)
 }catch{return out({error:'Operação inconclusiva; consulte o estado antes de repetir'},503)}finally{client?.close()}
})
