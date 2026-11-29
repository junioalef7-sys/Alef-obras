import { mapProviderStatus, syncCharge } from '../_shared/recebimento.mjs'
import 'jsr:@supabase/functions-js/edge-runtime.d.ts'
import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

const HML_PREVIEW_RE = /^https:\/\/obrix-restauracao-app-isolado-[a-z0-9-]+\.vercel\.app$/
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
function required(name: string) { const v = (Deno.env.get(name) || '').trim(); if (!v) throw new Error(`${name} não configurado.`); return v }
function baseUrl() {
  const explicit = (Deno.env.get('EFI_COBRANCAS_BASE_URL') || '').trim().replace(/\/$/, '')
  if (explicit) return explicit
  const pix = (Deno.env.get('EFI_PIX_BASE_URL') || '').trim()
  return pix.includes('pix-h.api.efipay.com.br') ? 'https://cobrancas-h.api.efipay.com.br' : 'https://cobrancas.api.efipay.com.br'
}
async function authToken(base: string) {
  const basic = btoa(`${required('EFI_COBRANCAS_CLIENT_ID')}:${required('EFI_COBRANCAS_CLIENT_SECRET')}`)
  const r = await fetch(`${base}/v1/authorize`, {
    method: 'POST',
    headers: { Authorization: `Basic ${basic}`, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify({ grant_type: 'client_credentials' }),
    signal: AbortSignal.timeout(12000),
  })
  const d = await r.json().catch(() => ({}))
  if (!r.ok || !d?.access_token) throw new Error(`Falha na autenticação Efí Cobranças (${r.status}).`)
  return String(d.access_token)
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeadersFor(req) })
  if (req.method !== 'POST') return json(req, { error: 'Método não permitido.' }, 405)
  const supabaseUrl = Deno.env.get('SUPABASE_URL') || '', serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || ''
  // Fail-closed: nunca executar fora do banco e das APIs de homologacao.
  let host = ''; try { host = new URL(supabaseUrl).hostname } catch {}
  if (host !== 'xavwkfgrnowmusbkbiea.supabase.co'
    || (Deno.env.get('EFI_PIX_BASE_URL') || '').trim() !== 'https://pix-h.api.efipay.com.br'
    || ((Deno.env.get('EFI_COBRANCAS_BASE_URL') || '').trim().replace(/\/$/, '') && (Deno.env.get('EFI_COBRANCAS_BASE_URL') || '').trim().replace(/\/$/, '') !== 'https://cobrancas-h.api.efipay.com.br'))
    return json(req, { error: 'Ambiente nao autorizado para a funcao de teste.' }, 503)
  if (!serviceKey) return json(req, { error: 'Configuração indisponível.' }, 503)
  const access = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '').trim()
  if (!access) return json(req, { error: 'Não autenticado.' }, 401)
  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } })
  const { data: u, error: ue } = await admin.auth.getUser(access); const user = u?.user
  if (ue || !user) return json(req, { error: 'Sessão inválida.' }, 401)
  if (!['231e8d54-eee8-4ba9-b632-077c38179706', 'cf50c1d8-6c07-468d-92d0-e2291325bd02'].includes(user.id)) {
    return json(req, { error: 'Acesso reservado a testers HML.' }, 403)
  }

  let body: any = {}; try { body = await req.json() } catch { return json(req, { error: 'JSON inválido.' }, 400) }
  const pagamentoId = String(body?.pagamentoId || '').trim(); if (!pagamentoId) return json(req, { error: 'Pagamento não informado.' }, 400)
  const { data: perfil } = await admin.from('perfis').select('empresa_id,papel').eq('id', user.id).single()
  if (!perfil?.empresa_id) return json(req, { error: 'Perfil sem empresa vinculada.' }, 403)
  if (!['proprietario', 'administrador'].includes(String(perfil.papel || ''))) {
    return json(req, { error: 'Apenas proprietário ou administrador pode conciliar cobranças de assinatura.' }, 403)
  }
  const { data: p, error: pe } = await admin.from('pagamentos_assinatura')
    .select('id,empresa_id,status,valor,metodo,moeda,provedor_pagamento_id,provedor_recurso_tipo,detalhes')
    .eq('id', pagamentoId).eq('empresa_id', perfil.empresa_id).eq('provedor', 'efi').single()
  if (pe || !p) return json(req, { error: 'Pagamento não encontrado.' }, 404)
  if (!['payment_link', 'payment'].includes(p.provedor_recurso_tipo) || !p.provedor_pagamento_id) {
    return json(req, { error: 'Cobrança Efí inválida para esta verificação.' }, 400)
  }
  try {
    const base = baseUrl(), token = await authToken(base)
    const r = await fetch(`${base}/v1/charge/${encodeURIComponent(String(p.provedor_pagamento_id))}`, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
      signal: AbortSignal.timeout(12000),
    })
    const d = await r.json().catch(() => ({})); const charge = d?.data || d
    if (!r.ok || !charge?.charge_id) return json(req, { error: 'Não foi possível consultar a cobrança na Efí.' }, 502)
    const expected = Math.round(Number(p.valor) * 100), total = Number(charge?.total || 0)
    if (total !== expected) return json(req, { error: 'Valor da cobrança diferente do valor esperado.' }, 409)
    const providerStatus = String(charge?.status || '').trim().toLowerCase()
    const localStatus = mapProviderStatus(providerStatus) || 'pendente'
    if (String(charge.charge_id) !== String(p.provedor_pagamento_id)) return json(req, { error: 'Identificador divergente' }, 409)
    if (p.detalhes?.serie === 'bloco1-hml-v1' && p.detalhes?.homologacao_teste === true) {
      const aplicado = await syncCharge(admin, p, charge, undefined)
      return json(req, { pagamentoId: p.id, status: localStatus, provedorStatus: providerStatus, aplicado, homologacao: true })
    }
    // Consulta de homologacao NAO ativa planos ou grava pagamentos fora do Bloco 1.
    return json(req, { pagamentoId: p.id, status: localStatus, provedorStatus: String(charge?.status || ''), aplicado: false, revertido: false, modo: 'somente_leitura' })
  } catch (err) {
    console.error('efi-reconciliar-cobranca: falha na conciliação', err instanceof Error ? err.message : 'erro_desconhecido')
    return json(req, { error: 'Não foi possível conciliar a cobrança na Efí. Tente novamente.' }, 503)
  }
})
