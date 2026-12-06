import { createClient } from 'npm:@supabase/supabase-js@2.118.0'
import { solicitarEstorno } from './estorno.mjs'

const HML = 'https://xavwkfgrnowmusbkbiea.supabase.co'
const EFI = 'https://cobrancas-h.api.efipay.com.br'
const PIX = 'https://pix-h.api.efipay.com.br'
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const env = (key: string) => (Deno.env.get(key) || '').trim()

Deno.serve(async req => {
  const origin = (req.headers.get('Origin') || '').trim()
  const cors: Record<string, string> = { 'Vary': 'Origin', 'Cache-Control': 'no-store' }
  const aceita = /^https:\/\/obrix-restauracao-app-isolado-20261118(?:-[a-z0-9-]+)?-obrix3\.vercel\.app$/.test(origin)
  if (aceita) {
    cors['Access-Control-Allow-Origin'] = origin
    cors['Access-Control-Allow-Methods'] = 'POST, OPTIONS'
    cors['Access-Control-Allow-Headers'] = 'authorization,apikey,x-client-info,content-type'
  }
  const resposta = (estado: string, status: number) => Response.json({ estado }, { status, headers: cors })
  if (origin && !aceita) return resposta('origem_invalida', 403)
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors })
  if (req.method !== 'POST') return resposta('metodo_invalido', 405)

  const pixUrl = env('EFI_PIX_BASE_URL').replace(/\/$/, '')
  if (
    env('SUPABASE_URL').replace(/\/$/, '') !== HML ||
    (env('EFI_COBRANCAS_BASE_URL') || EFI).replace(/\/$/, '') !== EFI ||
    (pixUrl && pixUrl !== PIX)
  ) {
    return resposta('ambiente_invalido', 503)
  }

  const token = req.headers.get('authorization') || ''
  if (!/^Bearer \S+$/i.test(token)) return resposta('autenticacao_necessaria', 401)
  const body = await req.json().catch(() => null)
  if (!body || typeof body.solicitacaoId !== 'string' || !UUID_RE.test(body.solicitacaoId)) {
    return resposta('pedido_invalido', 400)
  }

  const clientId = env('EFI_COBRANCAS_CLIENT_ID')
  const clientSecret = env('EFI_COBRANCAS_CLIENT_SECRET')
  if (!clientId || !clientSecret) return resposta('autenticacao_efi_indisponivel', 503)

  try {
    const usuario = createClient(HML, env('SUPABASE_ANON_KEY'), {
      global: { headers: { Authorization: token } },
      auth: { persistSession: false },
    })
    const { data: ident, error } = await usuario.auth.getUser(token.slice(7))
    if (error || !ident.user) return resposta('sessao_invalida', 401)
    const { data: ok } = await usuario.rpc('obrix_hml_admin_autorizado')
    if (ok !== true) return resposta('acesso_negado', 403)

    const admin = createClient(HML, env('SUPABASE_SERVICE_ROLE_KEY'), { auth: { persistSession: false } })
    const id = body.solicitacaoId
    const { data: sol } = await admin.from('obrix_solicitacoes_assinatura').select('pagamento_id').eq('id', id).single()
    const { data: pag } = sol && (await admin.from('pagamentos_assinatura').select('metodo').eq('id', sol.pagamento_id).single()) || {}
    if (pag?.metodo !== 'cartao') return resposta('pedido_de_cartao_invalido', 409)

    const { data: reserva, error: erro } = await usuario.rpc('obrix_hml_preparar_reembolso_cobranca', { p_solicitacao: id })
    if (erro || !reserva) return resposta('pedido_inelegivel', 409)

    const op = (opts: RequestInit): RequestInit => ({ ...opts, redirect: 'error', signal: AbortSignal.timeout(12000) })
    const oauth = await fetch(EFI + '/v1/authorize', op({
      method: 'POST',
      headers: { Authorization: 'Basic ' + btoa(clientId + ':' + clientSecret), 'Content-Type': 'application/json' },
      body: JSON.stringify({ grant_type: 'client_credentials' }),
    }))
    const cred = oauth.ok ? await oauth.json().catch(() => null) : null
    if (!cred?.access_token) return resposta('autenticacao_efi_indisponivel', 503)

    const headers = { Authorization: 'Bearer ' + cred.access_token, 'Content-Type': 'application/json' }
    const [estado, status] = await solicitarEstorno({
      reserva,
      pagamento: sol.pagamento_id,
      consultar: async (cid: string) => {
        const r = await fetch(EFI + '/v1/charge/' + encodeURIComponent(cid), op({ headers }))
        if (!r.ok) throw Error('consulta_charge_falhou')
        const b = await r.json().catch(() => null)
        return b?.code === 200 ? b.data : null
      },
      reservar: async () => {
        const r = await admin.rpc('obrix_hml_reservar_envio_cartao', { p_solicitacao: id, p_operador: ident.user.id })
        if (r.error) throw Error('reserva_envio_falhou')
        return r.data === true
      },
      enviar: async (cid: string, amount: number) => {
        const r = await fetch(EFI + '/v1/charge/card/' + encodeURIComponent(cid) + '/refund', op({
          method: 'POST',
          headers,
          body: JSON.stringify({ amount }),
        }))
        const b = await r.json().catch(() => null)
        return r.ok && b?.code === 200
      },
    })
    return resposta(estado, status)
  } catch {
    return resposta('conciliacao_indisponivel', 503)
  }
})
