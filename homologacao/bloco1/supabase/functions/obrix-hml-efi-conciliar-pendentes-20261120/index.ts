import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

// OBRIX | Reconciliacao Efí de homologacao | SOMENTE LEITURA.
// O uso de pg_cron + token de 256 bits no Vault não libera assinaturas.
// A confirmacao e o valor sao conferidos no provedor; nenhuma cobranca e criada.
const REF='xavwkfgrnowmusbkbiea'
const BASE='https://cobrancas-h.api.efipay.com.br'
const PIX='https://pix-h.api.efipay.com.br'
const LIMIT=25
const env=(key:string)=>String(Deno.env.get(key)||'').trim()
const reply=(body:unknown,status=200)=>new Response(JSON.stringify(body),{
  status,headers:{'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'}
})
const cents=(value:unknown)=>{
  const v=Number(value)
  return Number.isFinite(v)&&v>0&&Math.abs(v*100-Math.round(v*100))<0.00001
    ? Math.round(v*100):null
}
const isSimulated=(v:any)=>['true','1','sim','yes'].includes(String(v||'').toLowerCase())
function validHost(){
  try{return new URL(env('SUPABASE_URL')).hostname===REF+'.supabase.co' &&
    env('EFI_PIX_BASE_URL')===PIX &&
    (!env('EFI_COBRANCAS_BASE_URL') || env('EFI_COBRANCAS_BASE_URL').replace(/\/$/,'')===BASE)
  }catch{return false}
}
async function oauth(){
  const id=env('EFI_COBRANCAS_CLIENT_ID'),secret=env('EFI_COBRANCAS_CLIENT_SECRET')
  if(!id||!secret)throw Error('configuracao_cobrancas_incompleta')
  const r=await fetch(BASE+'/v1/authorize',{
    method:'POST',
    headers:{'Authorization':'Basic '+btoa(id+':'+secret),
      'Content-Type':'application/json','Accept':'application/json'},
    body:JSON.stringify({grant_type:'client_credentials'}),
    redirect: 'error', signal: AbortSignal.timeout(12000)
  })
  if(!r.ok)throw Error('autenticacao_efi_rejeitada')
  const d=await r.json().catch(()=>null)
  if(typeof d?.access_token!=='string'||d.access_token.length<10)
    throw Error('token_efi_ausente')
  return d.access_token as string
}
async function consultar(token:string,chargeId:string){
  const r=await fetch(BASE+'/v1/charge/'+encodeURIComponent(chargeId),{
    method:'GET',headers:{Authorization:'Bearer '+token,Accept:'application/json'},
    redirect: 'error', signal: AbortSignal.timeout(12000)
  })
  if(!r.ok)throw Error('consulta_efi_http_'+r.status)
  const body=await r.json().catch(()=>null)
  if(body?.code!==200 || !body?.data)throw Error('resposta_efi_invalida')
  return body.data
}
Deno.serve(async(req:Request)=>{
  if(req.method!=='POST')return reply({ok:false,erro:'metodo_invalido'},405)
  if(!validHost())return reply({ok:false,erro:'fora_da_homologacao'},503)
  const token=req.headers.get('x-obrix-hml-cron-token')||''
  if(!/^[0-9a-f]{64}$/.test(token))return reply({ok:false,erro:'sem_autorizacao'},401)
  const svc=env('SUPABASE_SERVICE_ROLE_KEY')
  if(!svc)return reply({ok:false,erro:'backend_indisponivel'},503)
  const admin=createClient(env('SUPABASE_URL'),svc,{auth:{
    autoRefreshToken:false,persistSession:false}})
  const auth=await admin.rpc('obrix_hml_efi_cron_autorizar',{p_token:token})
  if(auth.error || auth.data!==true)return reply({ok:false,erro:'sem_autorizacao'},401)
  let body:any=null
  try{body=await req.json()}catch{return reply({ok:false,erro:'corpo_invalido'},400)}
  if(body?.acao!=='conferir')return reply({ok:false,erro:'acao_nao_permitida'},400)

  const base=await admin.from('pagamentos_assinatura')
    .select('id,empresa_id,assinatura_id,provedor_pagamento_id,provedor,provedor_recurso_tipo,plano,valor,moeda,status,detalhes,aplicado_em,revertido_em')
    .eq('provedor','efi').eq('provedor_recurso_tipo','payment_link')
    .in('status',['criado','pendente','aprovado'])
    .not('provedor_pagamento_id','is',null)
    .is('revertido_em',null).is('aplicado_em',null)
    .order('criado_em',{ascending:true}).limit(LIMIT)
  if(base.error)return reply({ok:false,erro:'consulta_registros_indisponivel'},503)
  const rows=base.data||[]
  const totals={inspecionadas:rows.length,pendentes:0,confirmacoes_elegiveis:0,
    divergencias:0,falhas:0,ignoradas:0}
  // Sem cobrancas pendentes, nao solicita token nem chama a Efí.
  if(!rows.length)return reply({ok:true,ambiente:'homologacao_isolada',
    modo:'somente_leitura',cobrancas_criadas:0,assinaturas_ativadas:0,
    limite_por_execucao:LIMIT,...totals})
  const plans=await admin.from('planos_assinatura').select('codigo,valor,ativo').eq('ativo',true)
  if(plans.error)return reply({ok:false,erro:'catalogo_indisponivel'},503)
  const catalog=new Map((plans.data||[]).map((x:any)=>[String(x.codigo),cents(x.valor)]))
  let efToken=''
  try{efToken=await oauth()}catch{return reply({ok:false,erro:'autenticacao_efi_indisponivel',
    modo:'somente_leitura',assinaturas_ativadas:0},502)}
  for(const row of rows){
    const id=String(row.provedor_pagamento_id||'')
    const expected=cents(row.valor)
    if(!/^\d{1,20}$/.test(id)||!row.empresa_id||!row.assinatura_id||
       expected===null||row.moeda!=='BRL'||!catalog.has(String(row.plano))||
       catalog.get(String(row.plano))!==expected||isSimulated(row.detalhes?.simulado)){
      totals.ignoradas++;continue
    }
    try{
      const d=await consultar(efToken,id)
      const actualId=String(d.charge_id??'')
      const actualCents=Number(d.total)
      if(actualId!==id||!Number.isSafeInteger(actualCents) || actualCents!==expected){
        totals.divergencias++;continue
      }
      const status=String(d.status||'').toLowerCase()
      if(status==='paid')totals.confirmacoes_elegiveis++
      else if(['new','link','waiting','unpaid','identified','approved','settled'].includes(status))
        totals.pendentes++
      else totals.ignoradas++
    }catch{totals.falhas++}
  }
  // APENAS DIAGNOSTICO: nenhum UPDATE, INSERT nem RPC de ativacao de plano.
  return reply({ok:true,ambiente:'homologacao_isolada',modo:'somente_leitura',
    cobrancas_criadas:0,assinaturas_ativadas:0,limite_por_execucao:LIMIT,...totals})
})
