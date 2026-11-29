import {createClient} from 'npm:@supabase/supabase-js@2.118.0'
import {solicitarEstorno} from './estorno.mjs'
const HML='https://xavwkfgrnowmusbkbiea.supabase.co'
const EFI='https://cobrancas-h.api.efipay.com.br'
const env=(key:string)=>(Deno.env.get(key)||'').trim()
Deno.serve(async req=>{
 const origin=req.headers.get('Origin')||''
 const cors:Record<string,string>={'Vary':'Origin','Cache-Control':'no-store'}
 const aceita=/^https:\/\/obrix-restauracao-app-isolado-20261118(?:-[a-z0-9-]+)?-obrix3\.vercel\.app$/.test(origin)
 if(aceita){cors['Access-Control-Allow-Origin']=origin;cors['Access-Control-Allow-Methods']='POST, OPTIONS';cors['Access-Control-Allow-Headers']='authorization,apikey,x-client-info,content-type'}
 const resposta=(estado:string,status:number)=>Response.json({estado},{status,headers:cors})
 if(origin&&!aceita)return resposta('origem_invalida',403)
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors})
 if(req.method!=='POST')return resposta('metodo_invalido',405)
 if(env('SUPABASE_URL').replace(/\/$/,'')!==HML || (env('EFI_COBRANCAS_BASE_URL')||EFI).replace(/\/$/,'')!==EFI) return resposta('ambiente_invalido',503)
 const token=req.headers.get('authorization')||''
 if(!/^Bearer \S+$/i.test(token))return resposta('autenticacao_necessaria',401)
 const body=await req.json().catch(()=>null)
 if(!body||typeof body.solicitacaoId!=='string'||!/^[0-9a-f-]{36}$/i.test(body.solicitacaoId))return resposta('pedido_invalido',400)
 try{
   const usuario=createClient(HML,env('SUPABASE_ANON_KEY'),{global:{headers:{Authorization:token}},auth:{persistSession:false}})
   const {data:ident,error}=await usuario.auth.getUser(token.slice(7))
   if(error||!ident.user)return resposta('sessao_invalida',401)
   const {data:ok}=await usuario.rpc('obrix_hml_admin_autorizado')
   if(ok!==true)return resposta('acesso_negado',403)
   const admin=createClient(HML,env('SUPABASE_SERVICE_ROLE_KEY'),{auth:{persistSession:false}})
   const id=body.solicitacaoId
   const {data:sol}=await admin.from('obrix_solicitacoes_assinatura').select('pagamento_id').eq('id',id).single()
   const {data:pag}=sol&&await admin.from('pagamentos_assinatura').select('metodo').eq('id',sol.pagamento_id).single()||{}
   if(pag?.metodo!=='cartao')return resposta('pedido_de_cartao_invalido',409)
   const {data:reserva,error:erro}=await usuario.rpc('obrix_hml_preparar_reembolso_cobranca',{p_solicitacao:id})
   if(erro||!reserva)return resposta('pedido_inelegivel',409)
   const op=(opts:RequestInit):RequestInit=>({...opts,redirect:'error',signal:AbortSignal.timeout(12000)})
   const oauth=await fetch(EFI+'/v1/authorize',op({method:'POST',headers:{Authorization:'Basic '+btoa(env('EFI_COBRANCAS_CLIENT_ID')+':'+env('EFI_COBRANCAS_CLIENT_SECRET')),'Content-Type':'application/json'},body:JSON.stringify({grant_type:'client_credentials'})}))
   const cred=oauth.ok?await oauth.json():null
   if(!cred?.access_token)return resposta('autenticacao_efi_indisponivel',503)
   const headers={Authorization:'Bearer '+cred.access_token,'Content-Type':'application/json'}
   const [estado,status]=await solicitarEstorno({reserva,pagamento:sol.pagamento_id,
     consultar:async(cid:string)=>{const r=await fetch(EFI+'/v1/charge/'+cid,op({headers}));if(!r.ok)throw Error();const b=await r.json();return b.code===200?b.data:null},
     reservar:async()=>{const r=await admin.rpc('obrix_hml_reservar_envio_cartao',{p_solicitacao:id,p_operador:ident.user.id});if(r.error)throw Error();return r.data===true},
     enviar:async(cid:string,amount:number)=>{const r=await fetch(EFI+'/v1/charge/card/'+cid+'/refund',op({method:'POST',headers,body:JSON.stringify({amount})}));return r.ok&&(await r.json()).code===200}})
   return resposta(estado,status)
 }catch{return resposta('conciliacao_indisponivel',503)}
})
