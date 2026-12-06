import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

// OBRIX HML: uma cobranca NOVA, exclusiva do ensaio de cartao.
// Nao recebe dados nem tokens de cartao; nao vincula pagamentos a assinaturas.
const PROJECT='xavwkfgrnowmusbkbiea'
const BASE='https://cobrancas-h.api.efipay.com.br'
const PIX='https://pix-h.api.efipay.com.br'
const AMOUNT=3990
const ID='obrix_hml_cartao_20261120'
const env=(key:string)=>String(Deno.env.get(key)||'').trim()
const respond=(data:unknown,status=200)=>new Response(JSON.stringify(data),{
  status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}
})
function environmentOk(){
  try{
    return new URL(env('SUPABASE_URL')).hostname===PROJECT+'.supabase.co'
      && env('EFI_PIX_BASE_URL')===PIX
      && (!env('EFI_COBRANCAS_BASE_URL')||env('EFI_COBRANCAS_BASE_URL').replace(/\/$/,'')===BASE)
  }catch{return false}
}
async function accessToken(){
  const id=env('EFI_COBRANCAS_CLIENT_ID')
  const secret=env('EFI_COBRANCAS_CLIENT_SECRET')
  if(!id||!secret)throw Error('credenciais_indisponiveis')
  const r=await fetch(BASE+'/v1/authorize',{
    method:'POST',headers:{Authorization:'Basic '+btoa(id+':'+secret),
      Accept:'application/json','Content-Type':'application/json'},
    body:JSON.stringify({grant_type:'client_credentials'}),
    redirect: 'error', signal: AbortSignal.timeout(12000)
  })
  if(!r.ok)throw Error('oauth_http_'+r.status)
  const json=await r.json().catch(()=>null)
  if(typeof json?.access_token!=='string'||json.access_token.length<10)
    throw Error('oauth_token_ausente')
  return json.access_token as string
}
function fail(code:string,status=502){return respond({ok:false,erro:code,ambiente:'homologacao',
  cobrancas_reais:0,assinaturas_ativadas:0},status)}
Deno.serve(async(req:Request)=>{
  if(req.method!=='POST')return fail('metodo_invalido',405)
  if(!environmentOk())return fail('ambiente_incorreto',503)
  const rawToken=req.headers.get('x-obrix-hml-cron-token')||''
  if(!/^[0-9a-f]{64}$/.test(rawToken))return fail('nao_autorizado',401)
  const service=env('SUPABASE_SERVICE_ROLE_KEY')
  if(!service)return fail('backend_incompleto',503)
  const admin=createClient(env('SUPABASE_URL'),service,{auth:{persistSession:false,autoRefreshToken:false}})
  const auth=await admin.rpc('obrix_hml_efi_cron_autorizar',{p_token:rawToken})
  if(auth.error||auth.data!==true)return fail('nao_autorizado',401)
  let payload:any
  try{payload=await req.json()}catch{return fail('corpo_invalido',400)}
  if(payload?.acao!=='criar'&&payload?.acao!=='consultar')return fail('acao_invalida',400)
  const db=()=>admin.from('obrix_hml_efi_cartao_ensaio')
  const select=await db().select('estado,charge_id,total_centavos,status_efi').eq('id',1).maybeSingle()
  if(select.error)return fail('leitura_indisponivel',503)
  let row=select.data
  if(payload.acao==='criar'){
    if(row)return respond({ok:true,ambiente:'homologacao',reutilizado:true,
      estado:row.estado,charge_id:row.charge_id||null,valor_centavos:AMOUNT,
      assinaturas_ativadas:0})
    const reservation=await db().insert({id:1,estado:'criando',total_centavos:AMOUNT})
      .select('id').single()
    if(reservation.error||!reservation.data)
      return fail('ensaio_ja_reservado',409)
    let stage:'erro_efi'|'inconclusiva'='inconclusiva'
    try{
      const token=await accessToken()
      const request={
        items:[{name:'OBRIX PLANO MENSAL ENSAIO CARTAO HOMOLOGACAO NAO PAGAR',value:AMOUNT,amount:1}],
        metadata:{custom_id:ID}
      }
      const r=await fetch(BASE+'/v1/charge',{
        method:'POST',headers:{Authorization:'Bearer '+token,
          Accept:'application/json','Content-Type':'application/json'},
        body:JSON.stringify(request),redirect: 'error', signal: AbortSignal.timeout(12000)
      })
      // Validacao rejeitada 4xx: nao assumimos criacao; registrar falha, sem retry automatico.
      if(!r.ok){
        if(r.status>=400&&r.status<500)stage='erro_efi'
        throw Error('efipay_http_'+r.status)
      }
      const json=await r.json().catch(()=>null)
      const d=json?.data
      const id=String(d?.charge_id??'')
      if(json?.code!==200||!/^\d{1,20}$/.test(id)||
         Number(d?.total)!==AMOUNT||d?.status!=='new')
        throw Error('resposta_efi_inconsistente')
      const saved=await db().update({estado:'criada',charge_id:id,status_efi:'new',
        atualizado_em:new Date().toISOString()})
        .eq('id',1).eq('estado','criando').is('charge_id',null)
        .select('charge_id').single()
      if(saved.error||saved.data?.charge_id!==id)
        throw Error('registro_pendente_revisao')
      return respond({ok:true,ambiente:'homologacao',charge_id:id,status_efi:'new',
        valor_centavos:AMOUNT,cobranca_teste_criada:true,assinaturas_ativadas:0})
    }catch(e){
      await db().update({estado:stage,atualizado_em:new Date().toISOString()})
        .eq('id',1).eq('estado','criando').is('charge_id',null)
      return fail(e instanceof Error?e.message:'erro_desconhecido')
    }
  }
  if(!row||row.estado!=='criada'||!row.charge_id)
    return respond({ok:true,ambiente:'homologacao',estado:row?.estado||'nao_criada',
      assinaturas_ativadas:0})
  try{
    const token=await accessToken()
    const r=await fetch(BASE+'/v1/charge/'+encodeURIComponent(row.charge_id),{
      headers:{Authorization:'Bearer '+token,Accept:'application/json'},
      redirect: 'error', signal: AbortSignal.timeout(12000)
    })
    if(!r.ok)return fail('consulta_http_'+r.status)
    const json=await r.json().catch(()=>null)
    const data=json?.data
    if(json?.code!==200||String(data?.charge_id)!==row.charge_id||
       Number(data?.total)!==AMOUNT)
      return fail('consulta_divergente',409)
    const st=String(data.status||'')
    return respond({ok:true,ambiente:'homologacao',charge_id:row.charge_id,
      valor_centavos:AMOUNT,status_efi:st,
      elegivel_para_ativacao:false,
      motivo:'ensaio_nao_vinculado_a_assinatura',
      assinaturas_ativadas:0})
  }catch{return fail('consulta_indisponivel')}
})
