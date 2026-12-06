import { mapProviderStatus, syncCharge } from '../_shared/recebimento.mjs'
import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'
import { timingSafeEqual } from 'node:crypto'

const MAX_BODY = 32768
const TOKEN_RE = /^[A-Za-z0-9._-]{8,320}$/

function required(name: string) {
  const v = (Deno.env.get(name) || '').trim()
  if (!v) throw new Error(`${name} não configurado.`)
  return v
}
function baseUrl() {
  const explicit = (Deno.env.get('EFI_COBRANCAS_BASE_URL') || '').trim().replace(/\/$/, '')
  if (explicit && explicit !== 'https://cobrancas-h.api.efipay.com.br') {
    throw new Error('Configuração Efí fora de homologação')
  }
  if (explicit) return explicit
  const pix = (Deno.env.get('EFI_PIX_BASE_URL') || '').trim()
  if (pix !== 'https://pix-h.api.efipay.com.br') {
    throw new Error('Endereço Pix de homologação obrigatório')
  }
  return 'https://cobrancas-h.api.efipay.com.br'
}
async function authToken(base: string) {
  const basic = btoa(`${required('EFI_COBRANCAS_CLIENT_ID')}:${required('EFI_COBRANCAS_CLIENT_SECRET')}`)
  const r = await fetch(`${base}/v1/authorize`, {
    method: 'POST',
    headers: { Authorization: `Basic ${basic}`, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ grant_type: 'client_credentials' }),
    redirect: 'error', signal: AbortSignal.timeout(12000),
  })
  const d = await r.json().catch(() => ({}))
  if (!r.ok || !d?.access_token) throw new Error(`Falha na autenticação Efí Cobranças (${r.status}).`)
  return String(d.access_token)
}
function safeEqual(a: string, b: string) {
  const aa = new TextEncoder().encode(a), bb = new TextEncoder().encode(b)
  return aa.length === bb.length && timingSafeEqual(aa, bb)
}
function webhookHmac() {
  const secret = required('EFI_COBRANCAS_WEBHOOK_HMAC')
  if (secret.length < 32) throw new Error('Segredo do webhook com tamanho insuficiente')
  return secret
}
async function extractNotification(req: Request): Promise<{ token: string; tooLarge: boolean }> {
  if (Number(req.headers.get('content-length') || 0) > MAX_BODY) return { token: '', tooLarge: true }
  const reader = req.body?.getReader()
  if (!reader) return { token: '', tooLarge: false }
  const buffer = new Uint8Array(MAX_BODY)
  let size = 0
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      if (value.length > MAX_BODY - size) {
        await reader.cancel().catch(() => {})
        return { token: '', tooLarge: true }
      }
      buffer.set(value, size)
      size += value.length
    }
  } finally {
    reader.releaseLock()
  }
  if (!size) return { token: '', tooLarge: false }
  const raw = buffer.subarray(0, size)
  const text = new TextDecoder('utf-8', { fatal: false }).decode(raw)
  const ct = (req.headers.get('content-type') || '').toLowerCase()
  try {
    if (ct.includes('application/json')) {
      const j = JSON.parse(text)
      return { token: String(j?.notification || '').trim(), tooLarge: false }
    }
    if (ct.includes('multipart/form-data')) {
      const synthetic = new Request('https://internal.local/', {
        method: 'POST',
        headers: { 'content-type': req.headers.get('content-type') || '' },
        body: raw,
      })
      const f = await synthetic.formData()
      return { token: String(f.get('notification') || '').trim(), tooLarge: false }
    }
    const p = new URLSearchParams(text)
    return { token: String(p.get('notification') || '').trim(), tooLarge: false }
  } catch {
    return { token: '', tooLarge: false }
  }
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return new Response('Método não permitido', { status: 405 })
  const supabaseUrl = Deno.env.get('SUPABASE_URL') || ''
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || ''
  // Fail closed: função exclusiva do projeto de homologação isolado.
  let host = ''
  try { host = new URL(supabaseUrl).hostname } catch {}
  if (host !== 'xavwkfgrnowmusbkbiea.supabase.co') return new Response('Ambiente isolado obrigatório', { status: 503 })
  if (!serviceKey) return new Response('Configuração indisponível', { status: 503 })
  let expected = ''
  try { expected = webhookHmac() } catch { return new Response('Webhook não configurado', { status: 503 }) }
  const headerHmac = (req.headers.get('x-obrix-webhook-hmac') || '').trim()
  const queryHmac = (new URL(req.url).searchParams.get('hmac') || '').trim()
  const got = headerHmac || queryHmac
  if (!got || !safeEqual(got, expected)) return new Response('unauthorized', { status: 401 })

  const { token: notification, tooLarge } = await extractNotification(req)
  if (tooLarge) return new Response('Corpo excede o limite permitido', { status: 413 })
  if (!notification || !TOKEN_RE.test(notification)) return new Response('Token ausente ou inválido', { status: 400 })

  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } })
  // Guardar antes do GET: para a Efí, consultar o token equivale a recebê-lo.
  const { data: novo, error: reserveError } = await admin.rpc('obrix_hml_efi_reservar_notificacao', { p_token: notification })
  if (reserveError) return new Response('Não foi possível registrar notificação', { status: 503 })
  if (!novo) return new Response(null, { status: 204 })

  try {
    const base = baseUrl(), token = await authToken(base)
    const r = await fetch(`${base}/v1/notification/${encodeURIComponent(notification)}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
      redirect: 'error', signal: AbortSignal.timeout(12000),
    })
    const d = await r.json().catch(() => ({}))
    if (!r.ok || !Array.isArray(d?.data)) throw new Error('Falha ao validar notificação no provedor Efí')

    const latest = new Map<string, any>()
    for (const ev of d.data) {
      const chargeId = ev?.identifiers?.charge_id
      if (!chargeId) continue
      const key = String(chargeId), prev = latest.get(key)
      if (!prev || Number(ev?.id || 0) >= Number(prev?.id || 0)) latest.set(key, ev)
    }
    let pagamentosLocalizados = 0
    for (const [chargeId, ev] of latest.entries()) {
      const { data: p, error: findError } = await admin
        .from('pagamentos_assinatura')
        .select('id,empresa_id,status,valor,metodo,moeda,provedor_pagamento_id,detalhes')
        .eq('provedor', 'efi')
        .in('provedor_recurso_tipo', ['payment_link', 'payment'])
        .eq('provedor_pagamento_id', chargeId)
        .maybeSingle()
      if (findError) throw new Error('Erro ao localizar cobrança no OBRIX')
      if (!p?.id) continue
      pagamentosLocalizados++
      const providerStatus = String(ev?.status?.current || '').trim().toLowerCase()
      const localStatus = mapProviderStatus(providerStatus)
      if (!localStatus) continue
      const expectedCents = Math.round(Number(p.valor) * 100)
      const paidValue = ev?.value != null ? Number(ev.value) : null
      if (providerStatus === 'paid' && !Number.isFinite(paidValue)) {
        throw new Error('Valor confirmado ausente na notificação da Efí; necessária reconciliação')
      }
      if (providerStatus === 'paid' && paidValue !== expectedCents) {
        throw new Error('Valor confirmado pela Efí diferente do valor esperado: exigir revisão')
      }
      if (localStatus === 'pendente' && ['aprovado', 'reembolsado', 'estornado'].includes(p.status)) continue

      if (p.detalhes?.serie === 'bloco1-hml-v1' && p.detalhes?.homologacao_teste === true) {
        const detail = await fetch(`${base}/v1/charge/${encodeURIComponent(chargeId)}`, {
          headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
          redirect: 'error', signal: AbortSignal.timeout(12000),
        })
        if (!detail.ok) throw new Error('Consulta financeira indisponível')
        const detailBody = await detail.json().catch(() => null)
        if (!detailBody?.data) throw new Error('Resposta financeira da Efí inválida')
        await syncCharge(admin, p, detailBody.data, providerStatus === 'paid' ? paidValue : undefined)
        continue
      }

      // Fail-closed em HML: cobranças fora do Bloco 1 nunca ativam assinaturas via webhook.
      const teste = ['true', '1', 'sim', 'yes'].includes(String(p.detalhes?.homologacao_teste ?? false).toLowerCase()) ||
        ['true', '1', 'sim', 'yes'].includes(String(p.detalhes?.simulado ?? false).toLowerCase())
      if (teste) {
        const { error: te } = await admin.from('pagamentos_assinatura').update({
          detalhes: {
            ...(p.detalhes || {}),
            ultima_notificacao_hml: ev,
            status_provedor_hml: localStatus,
            notificacao_hml_em: new Date().toISOString(),
          },
        }).eq('id', p.id)
        if (te) throw new Error('Falha ao registrar notificação de homologação')
      }
    }
    if (latest.size > 0 && pagamentosLocalizados === 0) {
      throw new Error('Notificação sem cobranças OBRIX correspondentes')
    }
    const { error: doneError } = await admin.rpc('obrix_hml_efi_finalizar_notificacao', { p_token: notification, p_erro: null })
    if (doneError) throw new Error('Falha ao concluir notificação no registro interno')
  } catch (e) {
    const errorMsg = e instanceof Error ? e.message : 'erro inesperado'
    console.error('Webhook Efí: falha na conciliação', errorMsg)
    // Registrar para replay. HTTP 503 isoladamente NÃO garante reenvio pela Efí após GET.
    const { error: logError } = await admin.rpc('obrix_hml_efi_finalizar_notificacao', { p_token: notification, p_erro: errorMsg })
    if (logError) console.error('Webhook Efí: falha ao registrar pendência')
    return new Response('Falha temporária na conciliação', { status: 503 })
  }
  return new Response('ok', { status: 200 })
})
