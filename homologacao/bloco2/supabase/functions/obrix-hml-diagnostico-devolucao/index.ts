import { corsHeadersFor } from '../_shared/cors-hml.mjs'
import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

function required(name: string) { const value=(Deno.env.get(name)||'').trim(); if(!value) throw new Error(`${name} não configurado.`); return value }
function pem(name:string) {
    if(name==='EFI_PIX_CERT_PEM'){
      const cert=(Deno.env.get(name)||'').trim();
      if(cert)return cert.replace(/\\n/g,'\n');
      const b64=(Deno.env.get('EFI_PIX_CERT_B64')||'').trim();
      if(!b64||!/^[A-Za-z0-9+/]*={0,2}$/.test(b64))throw Error('Certificado sandbox ausente')
      return new TextDecoder('utf-8',{fatal:true}).decode(Uint8Array.from(atob(b64),c=>c.charCodeAt(0))).trim()
    }
    return required(name).replace(/\\n/g,'\n');
  }
function baseUrl() { return (Deno.env.get('EFI_PIX_BASE_URL')||'https://pix-h.api.efipay.com.br').replace(/\/$/,'') }
function makeClient() { return Deno.createHttpClient({ cert:pem('EFI_PIX_CERT_PEM'), key:pem('EFI_PIX_KEY_PEM') }) }
async function token(base:string,client:Deno.HttpClient){
  const basic=btoa(`${required('EFI_PIX_CLIENT_ID')}:${required('EFI_PIX_CLIENT_SECRET')}`)
  const r=await fetch(`${base}/oauth/token`,{method:'POST',client,redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:`Basic ${basic}`,'Content-Type':'application/json',Accept:'application/json'},body:JSON.stringify({grant_type:'client_credentials'})})
  const d=await r.json().catch(()=>({}))
  if(!r.ok||!d?.access_token) throw new Error(`Falha na autenticação Efí (${r.status}).`)
  return String(d.access_token)
}
async function getCharge(base:string,client:Deno.HttpClient,accessToken:string,txid:string){
  const r=await fetch(`${base}/v2/cob/${encodeURIComponent(txid)}`,{client,redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:`Bearer ${accessToken}`,Accept:'application/json'}})
  const d=await r.json().catch(()=>({}))
  return {r,d}
}

Deno.serve(async(req:Request)=>{
  const cors = corsHeadersFor(req)
  if (!cors) return new Response('Origem não permitida', {
    status: 403, headers: { 'Vary': 'Origin', 'Cache-Control': 'no-store' },
  })
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors })
  const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
    status, headers: { ...cors, 'Content-Type': 'application/json; charset=utf-8' },
  })
 if(req.method!=='POST')return json({error:'Método não permitido'},405)
 const url=Deno.env.get('SUPABASE_URL')||''
 const base='https://pix-h.api.efipay.com.br'
 if(url!=='https://xavwkfgrnowmusbkbiea.supabase.co'||(Deno.env.get('EFI_PIX_BASE_URL')||'').trim()!==base)return json({error:'Ambiente não autorizado'},503)
 const bearer=req.headers.get('Authorization')||''
 if(!/^Bearer \S+$/i.test(bearer))return json({error:'Sessão inválida'},401)
 let client:Deno.HttpClient|null=null
 try{
 const sb=createClient(url,required('SUPABASE_ANON_KEY'),{global:{headers:{Authorization:bearer}},auth:{persistSession:false,autoRefreshToken:false}})
 const {data:u,error:ue}=await sb.auth.getUser()
 if(ue||!u.user)return json({error:'Sessão inválida'},401)
 const {data:ok,error:ae}=await sb.rpc('obrix_hml_admin_autorizado')
 if(ae||ok!==true)return json({error:'Acesso administrativo negado'},403)
 const body=await req.json().catch(()=>({}))
 const preparar=body?.acao==='preparar_mensal'
 const admin=createClient(url,required('SUPABASE_SERVICE_ROLE_KEY'),{auth:{persistSession:false,autoRefreshToken:false}})
 const {data:rows,error}=await admin.from('pagamentos_assinatura').select('id,plano,provedor_preferencia_id,detalhes').eq('provedor','efi').eq('metodo','pix').eq('detalhes->>homologacao_teste','true').order('criado_em',{ascending:false}).limit(10)
 if(error)return json({error:'Consulta local indisponível'},503)
 client=makeClient();const access=await token(base,client)
 const resultados=[]
 for(const pg of rows||[]){
  const txid=String(pg.provedor_preferencia_id||'')
  if(!/^[a-zA-Z0-9]{26,35}$/.test(txid))continue
  const {r,d}=await getCharge(base,client,access,txid)
  const pix=Array.isArray(d?.pix)?d.pix:[]
  const esperado=Number(pg.detalhes?.efi_valor_cobrado)
  const recebido=pix.length===1?Number(pix[0]?.valor):0
  const confirmado=r.ok&&d?.txid===txid&&d?.status==='CONCLUIDA'&&esperado===1&&Number(d?.valor?.original)===esperado&&recebido===esperado&&/^E[A-Za-z0-9]{31}$/.test(String(pix[0]?.endToEndId||''))
  if(preparar&&pg.plano==='mensal'&&confirmado){
   const e2eid=String(pix[0].endToEndId)
   const pr=await fetch(base+'/v2/pix/'+encodeURIComponent(e2eid),{client,redirect:'error',signal:AbortSignal.timeout(15000),headers:{Authorization:'Bearer '+access,Accept:'application/json'}})
   const original=await pr.json().catch(()=>({}))
   if(!pr.ok)return json({error:'Consulta do Pix original falhou na Efí (HTTP '+pr.status+'). Verifique o escopo pix.read.',codigo:'PIX_CONSULTA'},409)
   if(original.endToEndId!==e2eid||original.txid!==txid||Number(original.valor)!==1)return json({error:'Identificação ou valor do Pix original divergente.',codigo:'PIX_DIVERGENTE'},409)
   for(const h of [pix[0].devolucoes,original.devolucoes])if(h!==undefined&&(!Array.isArray(h)||h.length!==0))return json({error:'Pix possui devolução ou histórico inválido. Revisão necessária.',codigo:'PIX_HISTORICO'},409)
   const {data:old,error:oe}=await admin.from('obrix_hml_pix_devolucao_teste').select('pagamento_id,e2eid,devolucao_id,status').eq('pagamento_id',pg.id).maybeSingle()
   if(oe)return json({error:'Reserva indisponível'},503)
   if(old){if(old.e2eid!==e2eid)return json({error:'Identificador divergente'},409);return json({homologacao:true,preparado:true,status:old.status,devolucaoId:old.devolucao_id,valor:1})}
   const id=String(pg.id).replace(/-/g,'')
   const {error:ie}=await admin.from('obrix_hml_pix_devolucao_teste').insert({pagamento_id:pg.id,e2eid,devolucao_id:id,valor:1,operador_id:u.user.id})
   if(ie){console.warn('Reserva Pix HML:',ie.code);return json({error:'Reserva não criada. Código do banco: '+(ie.code||'indisponível'),codigo:'RESERVA_BANCO'},409)}
   return json({homologacao:true,preparado:true,status:'preparado',devolucaoId:id,valor:1})
  }
  resultados.push({pagamentoId:pg.id,plano:pg.plano,http:r.status,status:r.ok?String(d?.status||'INDEFINIDO'):'CONSULTA_FALHOU',valor:esperado,confirmado,possuiDevolucao:pix.some(x=>Array.isArray(x?.devolucoes)&&x.devolucoes.length>0)})
 }
 if(preparar)return json({error:'Pix mensal elegível não encontrado'},409)
 return json({homologacao:true,somenteLeitura:true,resultados})
 }catch{return json({error:'Não foi possível consultar a Efí de homologação'},503)}finally{client?.close()}
})
