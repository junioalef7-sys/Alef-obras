import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

// OBRIX | Ensaio UNICO de link Efí homologacao, independente de assinaturas.
// Rota privada, idempotente e sem remessa do link ao usuario. Nao faz INSERT em pagamentos_assinatura.
const REF='xavwkfgrnowmusbkbiea'
const BASE='https://cobrancas-h.api.efipay.com.br'
const PIX='https://pix-h.api.efipay.com.br'
const CENTS=3990
const CUSTOM='obrix_hml_unico_20261120'
const env=(name:string)=>String(Deno.env.get(name)||'').trim()
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{
 status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}
})
function safeEnv(){
 try{
  return new URL(env('SUPABASE_URL')).hostname===REF+'.supabase.co'
   && env('EFI_PIX_BASE_URL')===PIX
   && (!env('EFI_COBRANCAS_BASE_URL')||env('EFI_COBRANCAS_BASE_URL').replace(/\/$/,'')===BASE)
 }catch{return false}
}
async function authEfipay(){
 const client=env('EFI_COBRANCAS_CLIENT_ID'),secret=env('EFI_COBRANCAS_CLIENT_SECRET')
 if(!client||!secret)throw Error('credenciais_ausentes')
 const res=await fetch(BASE+'/v1/authorize',{
  method:'POST',headers:{Authorization:'Basic '+btoa(client+':'+secret),
   Accept:'application/json','Content-Type':'application/json'},
  body:JSON.stringify({grant_type:'client_credentials'}),
  redirect: 'error', signal: AbortSignal.timeout(12000)
 })
 if(!res.ok)throw Error('oauth_http_'+res.status)
 const obj=await res.json().catch(()=>null)
 if(typeof obj?.access_token!=='string'||obj.access_token.length<10)
  throw Error('oauth_token_ausente')
 return obj.access_token as string
}
async function consulta(token:string,id:string){
 const response=await fetch(BASE+'/v1/charge/'+encodeURIComponent(id),{
  headers:{Authorization:'Bearer '+token,Accept:'application/json'},
  redirect: 'error', signal: AbortSignal.timeout(12000)
 })
 if(!response.ok)throw Error('charge_get_http_'+response.status)
 const obj=await response.json().catch(()=>null)
 if(obj?.code!==200||!obj?.data)throw Error('charge_resposta_invalida')
 return obj.data
}

function classificarStatus(status:unknown):'confirmado_somente_diagnostico'|'baixa_manual_nao_elegivel'|'aguardando'|'rejeitado'|'desconhecido'{
 const s=String(status||'').toLowerCase()
 if(s==='paid')return 'confirmado_somente_diagnostico'
 if(s==='settled')return 'baixa_manual_nao_elegivel'
 if(['link','new','waiting','identified','approved'].includes(s))return 'aguardando'
 if(['unpaid','expired','refunded','canceled','contested'].includes(s))return 'rejeitado'
 return 'desconhecido'
}
function autoavaliar(){
 const casos=[
  ['link','aguardando'],['waiting','aguardando'],['identified','aguardando'],
  ['approved','aguardando'],['paid','confirmado_somente_diagnostico'],
  ['settled','baixa_manual_nao_elegivel'],['unpaid','rejeitado'],
  ['refunded','rejeitado'],['canceled','rejeitado'],
  ['expired','rejeitado'],['unknown','desconhecido']
 ] as const
 const falhas=casos.filter(([status,esperado])=>classificarStatus(status)!==esperado)
 return {ok:falhas.length===0,casos:casos.length,
   divergencias:falhas.length,assinaturas_ativadas:0,
   metodo:'ensaio_interno_sem_efi',modo:'somente_leitura'}
}

Deno.serve(async(req:Request)=>{
 if(req.method!=='POST')return reply({ok:false,erro:'metodo_invalido'},405)
 if(!safeEnv())return reply({ok:false,erro:'fora_homologacao'},503)
 const token=req.headers.get('x-obrix-hml-cron-token')||''
 if(!/^[a-f0-9]{64}$/.test(token))return reply({ok:false,erro:'nao_autorizado'},401)
 const svc=env('SUPABASE_SERVICE_ROLE_KEY')
 if(!svc)return reply({ok:false,erro:'backend_indisponivel'},503)
 const admin=createClient(env('SUPABASE_URL'),svc,{auth:{persistSession:false,autoRefreshToken:false}})
 const auth=await admin.rpc('obrix_hml_efi_cron_autorizar',{p_token:token})
 if(auth.error||auth.data!==true)return reply({ok:false,erro:'nao_autorizado'},401)
 let body:any
 try{body=await req.json()}catch{return reply({ok:false,erro:'corpo_invalido'},400)}
 const action=String(body?.acao||'')
 if(!['criar','consultar','autoavaliar'].includes(action))return reply({ok:false,erro:'acao_invalida'},400)
 if(action==='autoavaliar')return reply(autoavaliar())

 const table=()=>admin.from('obrix_hml_efi_link_ensaio')
 let result=await table().select('estado,charge_id,total_centavos,status_efi').eq('id',1).maybeSingle()
 if(result.error)return reply({ok:false,erro:'leitura_ensaio_falhou'},503)
 let row=result.data

 if(action==='criar'&&(!row||row.estado==='erro_efi')){
  // Reservar antes da solicitacao externa, impedindo uma segunda criacao mesmo em timeout.
  const reserved= !row
   ? await table().insert({id:1,estado:'criando',total_centavos:CENTS})
      .select('estado,charge_id,total_centavos,status_efi').single()
   : await table().update({estado:'criando',atualizado_em:new Date().toISOString()})
      .eq('id',1).eq('estado','erro_efi').is('charge_id',null)
      .select('estado,charge_id,total_centavos,status_efi').single()
  if(reserved.error){
   // Concorrencia: outra requisicao ja reservou a unica linha. Nao chamar Efí novamente.
   return reply({ok:false,erro:'ensaio_ja_reservado'},409)
  }
  row=reserved.data
  try{
   const efToken=await authEfipay()
   const payload={
    items:[{name:'OBRIX - PLANO MENSAL TESTE HOMOLOGACAO NAO PAGAR',value:CENTS,amount:1}],
    metadata:{custom_id:CUSTOM},
    settings:{payment_method:'all',request_delivery_address:false,
      expire_at:new Date(Date.now()+4*24*60*60*1000).toISOString().slice(0,10),
      message:'OBRIX HOMOLOGACAO - NAO EFETUAR PAGAMENTO'}
   }
   const response=await fetch(BASE+'/v1/charge/one-step/link',{
    method:'POST',
    headers:{Authorization:'Bearer '+efToken,Accept:'application/json','Content-Type':'application/json'},
    body:JSON.stringify(payload),
    redirect: 'error', signal: AbortSignal.timeout(12000)
   })
   if(!response.ok)throw Error('efipay_criacao_http_'+response.status)
   const data=await response.json().catch(()=>null)
   const charge=data?.data
   const chargeId=String(charge?.charge_id??'')
   if(data?.code!==200||!/^\d{1,20}$/.test(chargeId)
       ||charge?.total!==CENTS ||charge?.status!=='link')
    throw Error('efipay_retorno_inconsistente')
   const saved=await table().update({estado:'criada',charge_id:chargeId,status_efi:'link',
      atualizado_em:new Date().toISOString()})
      .eq('id',1).eq('estado','criando').select('estado,charge_id,status_efi').single()
   if(saved.error||!saved.data)throw Error('persistencia_identificador_inconclusiva')
   return reply({ok:true,ambiente:'homologacao',cobranca_sandbox_criada:true,
     charge_id:chargeId,status_efi:'link',valor_centavos:CENTS,
     assinatura_ativada:false,nenhuma_cobranca_real:true})
  }catch(e){
   await table().update({estado:'inconclusiva',atualizado_em:new Date().toISOString()})
    .eq('id',1).eq('estado','criando')
   return reply({ok:false,erro:e instanceof Error?e.message:'criacao_inconclusiva',
     nao_repetir_criacao:true,assinatura_ativada:false},502)
  }
 }

 if(!row)return reply({ok:true,ambiente:'homologacao',estado:'nao_iniciado',assinatura_ativada:false})
 if(action==='criar')return reply({ok:true,ambiente:'homologacao',reutilizado:true,
    estado:row.estado,charge_id:row.charge_id||null,assinatura_ativada:false})
 if(row.estado!=='criada'||!row.charge_id)
   return reply({ok:true,ambiente:'homologacao',estado:row.estado,sem_nova_criacao:true})

 try{
  const tokenEfipay=await authEfipay()
  const charge=await consulta(tokenEfipay,String(row.charge_id))
  const same=String(charge.charge_id??'')===row.charge_id && charge.total===CENTS
  if(!same)return reply({ok:false,erro:'cobranca_divergente',assinatura_ativada:false},409)
  return reply({ok:true,ambiente:'homologacao',charge_id:row.charge_id,
   status_efi:String(charge.status||'desconhecido'),
   classificacao:classificarStatus(charge.status),valor_centavos:charge.total,
   modo:'consulta_somente_leitura',assinatura_ativada:false})
 }catch(e){return reply({ok:false,erro:e instanceof Error?e.message:'consulta_indisponivel',
   assinatura_ativada:false},502)}
})
