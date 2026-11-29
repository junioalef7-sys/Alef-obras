import assert from 'node:assert/strict'
import {solicitarEstorno} from '../supabase/functions/obrix-hml-reembolso-cartao/estorno.mjs'
const base={reserva:{procedimento:'estorno_cartao_efi',cobranca_id:'123',centavos:3990},pagamento:'p',consultar:async()=>({charge_id:123,custom_id:'obrix_hml_p',payment:{method:'credit_card'},status:'paid',total:3990}),reservar:async()=>true,enviar:async()=>true}
assert.deepEqual(await solicitarEstorno(base),['em_processamento',202])
for(const mod of [{status:'approved'},{status:'refunded'},{charge_id:124},{total:1},{custom_id:'outro'},{payment:{method:'boleto'}}]) assert.equal((await solicitarEstorno({...base,consultar:async()=>({...await base.consultar(),...mod}),reservar:()=>assert.fail()}))[1],409)
assert.equal((await solicitarEstorno({...base,reservar:async()=>false,enviar:()=>assert.fail()}))[1],409)
assert.equal((await solicitarEstorno({...base,enviar:async()=>{throw Error()}}))[1],503)
