import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

// OBRIX HML - consulta avulsa Efí, SOMENTE LEITURA.
// Nunca recebe dados de cartao, nunca cria/baixa cobrancas, nunca ativa assinaturas.
const REF='xavwkfgrnowmusbkbiea'
const BASE='https://cobrancas-h.api.efipay.com.br'
const PIX='https://pix-h.api.efipay.com.br'
const env=(name:string)=>String(Deno.env.get(name)||'').trim()
const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{
 status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}
})
function ambienteCorreto(){
 try{
  return new URL(env('SUPABASE_URL')).hostname===REF+'.supabase.co'
    && env('EFI_PIX_BASE_URL')===PIX
    && (!env('EFI_COBRANCAS_BASE_URL')||env('EFI_COBRANCAS_BASE_URL').replace(/\/$/,'')===BASE)
 }catch{return false}
}
function classificar(status:string){
 switch(status.toLowerCase()){
  case 'paid':return 'confirmado_na_efi_sem_aplicacao'
  case 'approved':return 'aprovado_aguardando_credito'
  case 'settled':return 'baixa_manual_nao_confirmada'
  case 'link':case 'new':case 'waiting':case 'identified':return 'pendente'
  case 'unpaid':case 'expired':case 'canceled':case 'refunded':case 'contested':return 'nao_confirmado'
  default:return 'desconhecido_revisao'
 }
}
async function oauth(){
 const client=env('EFI_COBRANCAS_CLIENT_ID'),secret=env('EFI_COBRANCAS_CLIENT_SECRET')
 if(!client||!secret)throw Error('credenciais_indisponiveis')
 const r=await fetch(BASE+'/v1/authorize',{
  method:'POST',headers:{Authorization:'Basic '+btoa(client+':'+secret),
   'Content-Type':'application/json','Accept':'application/json'},
  body:JSON.stringify({grant_type:'client_credentials'}),
  redirect: 'error', signal: AbortSignal.timeout(12000)
 })
 if(!r.ok)throw Error('oauth_indisponivel')
 const body=await r.json().catch(()=>null)
 if(typeof body?.access_token!=='string'||body.access_token.length<10)
  throw Error('oauth_invalido')
 return body.access_token as string
}
Deno.serve(async(req:Request)=>{
 if(req.method!=='POST')return reply({ok:false,erro:'metodo_invalido'},405)
 if(!ambienteCorreto())return reply({ok:false,erro:'projeto_ou_api_incorretos'},503)
 const token=req.headers.get('x-obrix-hml-cron-token')||''
 if(!/^[0-9a-f]{64}$/.test(token))return reply({ok:false,erro:'sem_autorizacao'},401)
 const service=env('SUPABASE_SERVICE_ROLE_KEY')
 if(!service)return reply({ok:false,erro:'backend_indisponivel'},503)
 const db=createClient(env('SUPABASE_URL'),service,{auth:{
  persistSession:false,autoRefreshToken:false
 }})
 const check=await db.rpc('obrix_hml_efi_cron_autorizar',{p_token:token})
 if(check.error||check.data!==true)return reply({ok:false,erro:'sem_autorizacao'},401)
 let payload:any
 try{payload=await req.json()}catch{return reply({ok:false,erro:'corpo_invalido'},400)}
 const id=String(payload?.charge_id??'')
 if(payload?.acao!=='consultar'||!/^\d{1,20}$/.test(id))
  return reply({ok:false,erro:'charge_id_invalido'},400)
 try{
  const access=await oauth()
  const response=await fetch(BASE+'/v1/charge/'+id,{
   headers:{Authorization:'Bearer '+access,Accept:'application/json'},
   redirect: 'error', signal: AbortSignal.timeout(12000)
  })
  if(!response.ok)return reply({ok:false,erro:'efipay_consulta_http_'+response.status,
    assinaturas_ativadas:0},502)
  const data=await response.json().catch(()=>null)
  const charge=data?.data
  if(data?.code!==200 || !charge || String(charge.charge_id)!==id ||
     !Number.isSafeInteger(Number(charge.total)) || Number(charge.total)<0)
    return reply({ok:false,erro:'retorno_efi_invalido',assinaturas_ativadas:0},502)
  const status=String(charge.status||'')
  return reply({ok:true,ambiente:'homologacao_isolada',charge_id:id,
   total_centavos:Number(charge.total),status_efi:status,
   classificacao:classificar(status),
   modo:'somente_leitura',pagamentos_criados:0,assinaturas_ativadas:0})
 }catch{return reply({ok:false,erro:'efipay_indisponivel',
   assinaturas_ativadas:0},502)}
})
