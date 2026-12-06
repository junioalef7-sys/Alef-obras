import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

const HML_PREVIEW_RE = /^https:\/\/obrix-restauracao-app-isolado-20261118(?:-(?:[a-z0-9-]+-)?obrix3)?\.vercel\.app$/
const LOCAL_ORIGIN_RE = /^http:\/\/(?:127\.0\.0\.1|localhost)(?::\d{1,5})?$/

function corsHeadersFor(req: Request): Record<string, string> {
  const origin = (req.headers.get('Origin') || '').trim()
  const configured = (Deno.env.get('OBRIX_HML_ALLOWED_ORIGIN') || '')
    .split(',')
    .map(s => s.trim())
    .filter(Boolean)
  const allowed = !!origin && (configured.includes(origin) || HML_PREVIEW_RE.test(origin) || LOCAL_ORIGIN_RE.test(origin))
  const headers: Record<string, string> = {
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Vary': 'Origin',
  }
  if (allowed) headers['Access-Control-Allow-Origin'] = origin
  return headers
}

function json(req: Request, body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeadersFor(req), 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  })
}
function efiBaseUrl() { return (Deno.env.get('EFI_PIX_BASE_URL') || 'https://pix-h.api.efipay.com.br').replace(/\/$/, '') }
function required(name: string) {
  const value = (Deno.env.get(name) || '').trim()
  if (!value) throw new Error(`${name} não configurado.`)
  return value
}
function pem(name: string) {
  if (name === 'EFI_PIX_CERT_PEM') {
    const cert = (Deno.env.get(name) || '').trim()
    if (cert) return cert.replace(/\\n/g, '\n')
    const b64 = (Deno.env.get('EFI_PIX_CERT_B64') || '').trim()
    if (!b64 || !/^[A-Za-z0-9+/]*={0,2}$/.test(b64)) throw Error('Certificado sandbox ausente')
    return new TextDecoder('utf-8', { fatal: true }).decode(Uint8Array.from(atob(b64), c => c.charCodeAt(0))).trim()
  }
  return required(name).replace(/\\n/g, '\n')
}
function makeClient() { return Deno.createHttpClient({ cert: pem('EFI_PIX_CERT_PEM'), key: pem('EFI_PIX_KEY_PEM') }) }
async function getToken(baseUrl: string, client: Deno.HttpClient) {
  const basic = btoa(`${required('EFI_PIX_CLIENT_ID')}:${required('EFI_PIX_CLIENT_SECRET')}`)
  const response = await fetch(`${baseUrl}/oauth/token`, {
    method: 'POST',
    client,
    headers: { Authorization: `Basic ${basic}`, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ grant_type: 'client_credentials' }),
    redirect: 'error', signal: AbortSignal.timeout(12000),
  })
  const data = await response.json().catch(() => ({}))
  if (!response.ok || !data?.access_token) throw new Error(`Falha na autenticação Efí (${response.status}).`)
  return String(data.access_token)
}
async function efiFetch(baseUrl: string, client: Deno.HttpClient, token: string, path: string, init: RequestInit = {}) {
  const response = await fetch(`${baseUrl}${path}`, {
    ...init,
    client,
    headers: { Authorization: `Bearer ${token}`, Accept: 'application/json', 'Content-Type': 'application/json', ...(init.headers || {}) },
    redirect: 'error', signal: AbortSignal.timeout(12000),
  })
  const data = await response.json().catch(() => ({}))
  return { response, data }
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeadersFor(req) })
  if (req.method !== 'POST') return json(req, { error: 'Método não permitido.' }, 405)

  const supabaseUrl = Deno.env.get('SUPABASE_URL') || ''
  // Fail-closed: nunca executar fora do banco e das APIs de homologacao.
  let host = ''; try { host = new URL(supabaseUrl).hostname } catch {}
  if (host !== 'xavwkfgrnowmusbkbiea.supabase.co'
    || (Deno.env.get('EFI_PIX_BASE_URL') || '').trim() !== 'https://pix-h.api.efipay.com.br'
    || ((Deno.env.get('EFI_COBRANCAS_BASE_URL') || '').trim().replace(/\/$/, '') && (Deno.env.get('EFI_COBRANCAS_BASE_URL') || '').trim().replace(/\/$/, '') !== 'https://cobrancas-h.api.efipay.com.br'))
    return json(req, { error: 'Ambiente nao autorizado para a funcao de teste.' }, 503)
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || ''
  if (!serviceKey) return json(req, { error: 'Configuração indisponível.' }, 503)
  const accessToken = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim()
  if (!accessToken) return json(req, { error: 'Não autenticado.' }, 401)

  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } })
  const { data: userData, error: userError } = await admin.auth.getUser(accessToken)
  const user = userData?.user
  if (userError || !user) return json(req, { error: 'Sessão inválida.' }, 401)
  if (!['231e8d54-eee8-4ba9-b632-077c38179706', 'cf50c1d8-6c07-468d-92d0-e2291325bd02'].includes(user.id)) {
    return json(req, { error: 'Acesso reservado a testers HML.' }, 403)
  }

  let body: any = {}
  try { body = await req.json() } catch { return json(req, { error: 'JSON inválido.' }, 400) }

  const plano = String(body?.plano || '').toLowerCase()
  const integral = body.serie === 'bloco1-hml-v1'
  if (integral && !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(body.requestId || '')) {
    return json(req, { error: 'Pedido inválido' }, 400)
  }
  const baseRequestId = integral ? `bloco1:${user.id}:${plano}:${body.requestId}` : `hml_pix_${user.id}_${plano}_unico`
  if (!['mensal', 'anual'].includes(plano)) return json(req, { error: 'Plano inválido.' }, 400)

  const { data: perfil, error: perfilError } = await admin.from('perfis').select('empresa_id,papel').eq('id', user.id).single()
  if (perfilError || !perfil?.empresa_id) return json(req, { error: 'Perfil sem empresa vinculada.' }, 403)
  if (!['proprietario', 'administrador'].includes(String(perfil.papel || ''))) {
    return json(req, { error: 'Apenas proprietário ou administrador pode emitir cobranças de assinatura.' }, 403)
  }
  const { data: assinatura, error: assinaturaError } = await admin.from('assinaturas').select('id,plano,status').eq('empresa_id', perfil.empresa_id).single()
  if (assinaturaError || !assinatura?.id) return json(req, { error: 'Assinatura não encontrada.' }, 404)
  if (assinatura.plano === 'permanente' && assinatura.status === 'ativo') {
    return json(req, { error: 'Acesso permanente já está ativo; nenhuma nova cobrança é necessária.' }, 409)
  }
  const { data: planoDb, error: planoError } = await admin.from('planos_assinatura')
    .select('codigo,nome,valor,periodo,ativo').eq('codigo', plano).eq('ativo', true).single()
  if (planoError || !planoDb) return json(req, { error: 'Plano indisponível.' }, 404)

  const baseUrl = efiBaseUrl()
  const homologacao = baseUrl.includes('pix-h.api.efipay.com.br')
  const amount = homologacao && !integral ? '1.00' : Number(planoDb.valor).toFixed(2)

  // Verifica idempotência pelo mesmo requestId.
  const { data: existente } = await admin.from('pagamentos_assinatura')
    .select('id,status,checkout_url,pix_copia_cola,vencimento,provedor_preferencia_id,detalhes')
    .eq('provedor', 'efi')
    .eq('empresa_id', perfil.empresa_id)
    .eq('idempotency_key', baseRequestId)
    .maybeSingle()

  let idempotencyKey = baseRequestId
  if (existente) {
    const falhaSemCobranca = integral && existente.status === 'rejeitado' && !existente.provedor_preferencia_id && [400, 422].includes(existente.detalhes?.httpStatus)
    if (falhaSemCobranca) {
      idempotencyKey = `${baseRequestId}:retry:${existente.id}`
    } else {
      let qrData = existente.detalhes?.efi_qrcode || null
      let checkoutUrl = existente.checkout_url || null
      const locId = existente.detalhes?.efi?.loc?.id
      if (!qrData?.imagemQrcode && locId) {
        let client: Deno.HttpClient | null = null
        try {
          client = makeClient()
          const token = await getToken(baseUrl, client)
          const qrResult = await efiFetch(baseUrl, client, token, `/v2/loc/${encodeURIComponent(String(locId))}/qrcode`)
          if (qrResult.response.ok && qrResult.data) {
            qrData = qrResult.data
            checkoutUrl = qrData?.linkVisualizacao ? String(qrData.linkVisualizacao) : checkoutUrl
            await admin.from('pagamentos_assinatura').update({
              checkout_url: checkoutUrl,
              detalhes: {
                ...(existente.detalhes || {}),
                efi_qrcode: qrData,
                qr_recuperado_em: new Date().toISOString(),
              },
            }).eq('id', existente.id).eq('empresa_id', perfil.empresa_id)
          }
        } catch (_) {
          // Mantém a cobrança existente mesmo se a consulta visual do QR falhar.
        } finally {
          client?.close()
        }
      }
      return json(req, {
        pagamentoId: existente.id, status: existente.status, checkoutUrl,
        pixCopiaCola: existente.pix_copia_cola, qrCodeImage: qrData?.imagemQrcode || null,
        vencimento: existente.vencimento, reutilizado: true,
      })
    }
  }

  // Proteção contra cobranças pendentes simultâneas para a mesma empresa no Bloco 1.
  if (integral) {
    const { data: abertas, error: openErr } = await admin.from('pagamentos_assinatura')
      .select('id,status,metodo,plano,checkout_url,pix_copia_cola,vencimento,provedor_preferencia_id,detalhes')
      .eq('empresa_id', perfil.empresa_id)
      .eq('provedor', 'efi')
      .contains('detalhes', { serie: 'bloco1-hml-v1', homologacao_teste: true })
      .in('status', ['criado', 'pendente', 'processando'])
      .order('criado_em', { ascending: false })
      .limit(5)
    if (openErr) return json(req, { error: 'Não foi possível verificar cobranças em andamento.' }, 503)
    const ativa = (abertas || []).find(row => {
      const venc = Date.parse(row.vencimento || '')
      return !Number.isFinite(venc) || venc > Date.now()
    })
    if (ativa) {
      if (ativa.metodo === 'pix' && ativa.plano === plano && ativa.pix_copia_cola) {
        return json(req, {
          pagamentoId: ativa.id, status: ativa.status, checkoutUrl: ativa.checkout_url || null,
          pixCopiaCola: ativa.pix_copia_cola, qrCodeImage: ativa.detalhes?.efi_qrcode?.imagemQrcode || null,
          vencimento: ativa.vencimento, reutilizado: true,
        })
      }
      return json(req, {
        error: 'Já existe uma cobrança em andamento para esta empresa. Conclua, aguarde o vencimento ou concilie a cobrança atual antes de emitir outra.',
        pagamentoAbertoId: ativa.id,
      }, 409)
    }
  }

  const { data: pagamento, error: pagamentoError } = await admin.from('pagamentos_assinatura').insert({
    empresa_id: perfil.empresa_id, assinatura_id: assinatura.id, provedor: 'efi', metodo: 'pix', plano,
    status: 'criado', valor: planoDb.valor, moeda: 'BRL', idempotency_key: idempotencyKey,
    detalhes: { ...(integral ? { serie: 'bloco1-hml-v1' } : {}), homologacao_teste: homologacao },
  }).select('id').single()
  if (pagamentoError || !pagamento?.id) {
    return json(req, { error: 'Não foi possível iniciar o pagamento. Verifique se outra emissão está em andamento.' }, 409)
  }

  const txid = `obrix${String(pagamento.id).replace(/-/g, '').slice(0, 30)}`
  let client: Deno.HttpClient | null = null
  try {
    const pixKey = required('EFI_PIX_CHAVE')
    client = makeClient()
    const token = await getToken(baseUrl, client)

    const expiresSeconds = 24 * 60 * 60
    const expiresAt = new Date(Date.now() + expiresSeconds * 1000).toISOString()
    const chargePayload = {
      calendario: { expiracao: expiresSeconds }, valor: { original: amount }, chave: pixKey,
      solicitacaoPagador: `OBRIX - ${planoDb.nome || plano}`.slice(0, 140),
      infoAdicionais: [
        { nome: 'Pagamento OBRIX', valor: String(pagamento.id) }, { nome: 'Plano', valor: plano },
        ...(homologacao ? [{ nome: 'Homologação', valor: integral ? 'Plano integral em sandbox' : 'Teste R$ 1,00' }] : []),
      ],
    }

    let { response: chargeResponse, data: chargeData } = await efiFetch(baseUrl, client, token, `/v2/cob/${encodeURIComponent(txid)}`, { method: 'PUT', body: JSON.stringify(chargePayload) })
    if (chargeResponse.status === 409) {
      const existingCharge = await efiFetch(baseUrl, client, token, `/v2/cob/${encodeURIComponent(txid)}`)
      chargeResponse = existingCharge.response
      chargeData = existingCharge.data
    }
    if (!chargeResponse.ok || chargeData?.txid !== txid || chargeData?.valor?.original !== amount) {
      await admin.from('pagamentos_assinatura').update({
        status: [400, 422].includes(chargeResponse.status) ? 'rejeitado' : 'processando',
        provedor_preferencia_id: [400, 422].includes(chargeResponse.status) ? null : txid,
        detalhes: { ...(integral ? { serie: 'bloco1-hml-v1' } : {}), efi: chargeData, httpStatus: chargeResponse.status, homologacao_teste: homologacao, efi_valor_cobrado: amount },
      }).eq('id', pagamento.id).eq('empresa_id', perfil.empresa_id)
      return json(req, { error: 'A Efí não conseguiu criar a cobrança Pix.', httpEfipay: chargeResponse.status }, 502)
    }

    let qrData: any = null
    const locId = chargeData?.loc?.id
    if (locId) {
      const qrResult = await efiFetch(baseUrl, client, token, `/v2/loc/${encodeURIComponent(String(locId))}/qrcode`)
      if (qrResult.response.ok) qrData = qrResult.data
    }

    const pixCopiaCola = String(chargeData?.pixCopiaECola || qrData?.qrcode || '')
    const checkoutUrl = qrData?.linkVisualizacao ? String(qrData.linkVisualizacao) : null
    const { error: saveError } = await admin.from('pagamentos_assinatura').update({
      status: 'pendente', provedor_recurso_tipo: 'pix_cob', provedor_preferencia_id: txid,
      checkout_url: checkoutUrl, pix_copia_cola: pixCopiaCola || null, vencimento: expiresAt,
      aprovado_em: null,
      detalhes: {
        ...(integral ? { serie: 'bloco1-hml-v1' } : {}),
        efi: chargeData, efi_qrcode: qrData, homologacao_teste: homologacao,
        efi_valor_cobrado: amount, valor_plano: Number(planoDb.valor).toFixed(2),
        webhook_configurado: false,
      },
    }).eq('id', pagamento.id).eq('empresa_id', perfil.empresa_id)
    if (saveError) return json(req, { error: 'Cobrança criada, mas houve falha ao salvar localmente.' }, 500)

    return json(req, {
      pagamentoId: pagamento.id, status: 'pendente', metodo: 'pix', pixCopiaCola: pixCopiaCola || null,
      qrCodeImage: qrData?.imagemQrcode || null, checkoutUrl, vencimento: expiresAt, txid, aplicado: false,
      homologacao, valorCobranca: amount, webhookConfigurado: false,
    })
  } catch (err) {
    console.error('efi-criar-pix: falha de comunicação', err instanceof Error ? err.message : 'erro_desconhecido')
    const msg = 'Não foi possível concluir a comunicação com a Efí. Consulte o pedido antes de repetir.'
    await admin.from('pagamentos_assinatura').update({
      status: 'processando', provedor_preferencia_id: txid,
      detalhes: { ...(integral ? { serie: 'bloco1-hml-v1' } : {}), homologacao_teste: homologacao, erro: msg },
    }).eq('id', pagamento.id).eq('empresa_id', perfil.empresa_id)
    return json(req, { error: msg }, 503)
  } finally { client?.close() }
})
