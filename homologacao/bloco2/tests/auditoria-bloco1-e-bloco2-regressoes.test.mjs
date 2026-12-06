import assert from 'node:assert/strict'
import test from 'node:test'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { fileURLToPath } from 'node:url'
import { mapProviderStatus, confirmedRefunds, pixReceipt, chargeReceipt } from '../../bloco1/supabase/functions/_shared/recebimento.mjs'
import { solicitarEstorno } from '../supabase/functions/obrix-hml-reembolso-cartao/estorno.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const root = path.resolve(__dirname, '..', '..', '..')
const read = (...parts) => fs.readFileSync(path.join(root, ...parts), 'utf8').replace(/\r\n/g, '\n')

// --- C3 (Bloco 2) + C1 (Bloco 1): Isolamento estrito HML -> Produção ---
test('C3 B2 / C1 B1: .vercelignore exclui páginas administrativas, legadas e pastas de homologação', () => {
  const lines = read('.vercelignore').split('\n').map(s => s.trim()).filter(Boolean)
  for (const required of [
    'homologacao/bloco1/',
    'homologacao/bloco2/',
    'obrix-android-inicial/',
    'obrix-admin.html',
    'obrix-admin.js',
    'obrix-admin-notificacoes.js',
    'obrix-admin-manifest.webmanifest',
    'fotos-recuperadas.html',
  ]) {
    assert.ok(lines.includes(required), `.vercelignore deve incluir ${required}`)
  }
})

test('C3 B2: obrix-admin.js bloqueia domínio Preview sem ref HML e recusa resposta de produção', async () => {
  const src = read('obrix-admin.js')
  const runAdmin = async (host, ref, respUrl) => {
    const requests = [], clients = []
    const elements = new Map()
    const mkEl = (id) => ({
      id,
      value: id === 'adminEmail' ? 'a@b.com' : id === 'adminSenha' ? 'senha123' : '30',
      textContent: '',
      disabled: false,
      innerHTML: '',
      classList: { add() {}, remove() {}, toggle() {} },
      addEventListener() {},
      onclick: null,
      onchange: null,
    })
    const getEl = (id) => {
      if (!elements.has(id)) elements.set(id, mkEl(id))
      return elements.get(id)
    }
    const windowObj = {
      location: { hostname: host },
      __OBRIX_HML_PROJECT_REF: ref,
      supabase: {
        createClient: (url, key) => {
          clients.push({ url, key })
          return { auth: { getSession: async () => ({ data: { session: null } }), signInWithPassword: async () => ({ error: null }) } }
        },
      },
    }
    vm.runInNewContext(src, {
      window: windowObj,
      document: { readyState: 'complete', getElementById: getEl, addEventListener() {} },
      fetch: async url => { requests.push(url); return { ok: true, json: async () => ({ url: respUrl, publishableKey: 'pk' }) } },
      URL,
      console,
    }, { timeout: 3000 })
    await new Promise(r => setTimeout(r, 20))
    return { requests, clients, errMsg: getEl('adminLoginErro').textContent }
  }

  const noRef = await runAdmin('obrix-restauracao-app-isolado-xyz-obrix3.vercel.app', '', 'https://gnvclctqnwxnjxydzhwc.supabase.co')
  assert.equal(noRef.requests.length, 0, 'Preview sem ref HML não deve chamar fetch')
  assert.equal(noRef.clients.length, 0)

  const forgedProd = await runAdmin('obrix-restauracao-app-isolado-xyz-obrix3.vercel.app', 'xavwkfgrnowmusbkbiea', 'https://gnvclctqnwxnjxydzhwc.supabase.co')
  assert.equal(forgedProd.clients.length, 0, 'Preview deve recusar URL do Supabase oficial')

  const validHml = await runAdmin('obrix-restauracao-app-isolado-xyz-obrix3.vercel.app', 'xavwkfgrnowmusbkbiea', 'https://xavwkfgrnowmusbkbiea.supabase.co')
  assert.equal(validHml.clients[0]?.url, 'https://xavwkfgrnowmusbkbiea.supabase.co')
})

test('C3 B2: obrix-admin-notificacoes.js exige ambiente isolado fora do domínio oficial', async () => {
  const src = read('obrix-admin-notificacoes.js')
  const requests = [], clients = []
  let statusText = ''
  const app = { insertBefore() {} }
  const tableCard = {}
  const els = {
    adminApp: { querySelector: () => tableCard, insertBefore: () => {} },
    adminAvisoTitulo: { value: 'Aviso de teste' },
    adminAvisoMensagem: { value: 'Mensagem de teste' },
    adminAvisoStatus: { set textContent(v) { statusText = v }, get textContent() { return statusText }, className: '' },
    adminAvisoEnviar: { onclick: null, disabled: false, textContent: 'Enviar para todos' },
  }
  let createdSec = null
  const windowObj = {
    location: { hostname: 'obrix-restauracao-app-isolado-xyz-obrix3.vercel.app' },
    __OBRIX_HML_PROJECT_REF: '',
    supabase: { createClient: (url) => { clients.push(url); return { functions: { invoke: async () => ({ data: {} }) } } } },
  }
  vm.runInNewContext(src, {
    window: windowObj,
    document: {
      readyState: 'complete',
      getElementById: id => els[id] || null,
      createElement: () => { createdSec = { id: '', className: '', innerHTML: '', textContent: '' }; return createdSec },
      head: { appendChild() {} },
      addEventListener() {},
    },
    fetch: async url => { requests.push(url); return { ok: true, json: async () => ({ url: 'https://gnvclctqnwxnjxydzhwc.supabase.co', publishableKey: 'pk' }) } },
    setTimeout: fn => { fn(); return 1 },
    URL,
  }, { timeout: 3000 })
  assert.equal(typeof els.adminAvisoEnviar.onclick, 'function')
  await els.adminAvisoEnviar.onclick()
  assert.equal(requests.length, 0)
  assert.equal(clients.length, 0)
  assert.match(statusText, /bloqueadas fora do domínio oficial/i)
})

// --- C2 (Bloco 2) + C2/C3 (Bloco 1): Webhooks unificados e seguros ---
test('C2 B2 / C2 B1: webhooks de cobranças e _shared/recebimento.mjs idênticos nas duas árvores e sem fallback legado', () => {
  const w1 = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-cobrancas-webhook-hml-20261118', 'index.ts')
  const w2 = read('supabase', 'functions', 'efi-cobrancas-webhook-hml-20261118', 'index.ts')
  assert.equal(w1, w2)
  assert.equal(w1.includes('obrix_hml_aplicar_pagamento_assinatura'), false)
  assert.equal(w1.includes('obrix_hml_reverter_pagamento_assinatura'), false)
  assert.ok(w1.includes('syncCharge('))
  assert.ok(w1.includes('MAX_BODY = 32768'))
  assert.ok(w1.includes('TOKEN_RE = /^[A-Za-z0-9._-]{8,320}$/'))
  assert.ok(w1.includes('secret.length < 32'))
  assert.ok(w1.includes("req.headers.get('x-obrix-webhook-hmac')"))
  assert.ok(w1.includes('AbortSignal.timeout(12000)'))

  const r1 = read('homologacao', 'bloco1', 'supabase', 'functions', '_shared', 'recebimento.mjs')
  const r2 = read('supabase', 'functions', '_shared', 'recebimento.mjs')
  assert.equal(r1, r2)
  assert.ok(r1.includes('export function mapProviderStatus('))
  assert.ok(r1.includes('export function confirmedRefunds('))
  assert.ok(r1.includes('obrix_hml_registrar_devolucoes_pix'))
})

test('C2 B2 / C3 B1: remoção de código morto inseguro e compatibilidade do webhook Pix inbox', () => {
  const criarPix = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-criar-pix', 'index.ts')
  const criarCob = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-criar-cobranca-link', 'index.ts')
  for (const forbidden of ['derivedWebhookHmac', 'OBRIX_EFI_WEBHOOK_V1', 'x-skip-mtls-checking', 'ensureWebhook']) {
    assert.equal(criarPix.includes(forbidden), false)
  }
  assert.equal(criarCob.includes('OBRIX_EFI_COBRANCAS_WEBHOOK_V1'), false)

  const pixWh = read('supabase', 'functions', 'obrix-hml-pix-webhook-inbox-20261119', 'index.ts')
  assert.ok(pixWh.includes('/^obrix[0-9a-f]{30}$/'))
  assert.ok(pixWh.includes('/^E[a-zA-Z0-9]{31}$/'))
  assert.ok(pixWh.includes('assinaturas_ativadas:0'))
})

// --- A2/A3/B5 (Bloco 2): Estorno de cartão de crédito ---
test('A2/A3/B5 B2: adaptador de cartão diferencia estados refunded/contested/paid e endpoint valida UUID estrito', async () => {
  const base = {
    reserva: { procedimento: 'estorno_cartao_efi', cobranca_id: '123', centavos: 3990 },
    pagamento: 'p1',
    consultar: async () => ({ charge_id: 123, custom_id: 'obrix_hml_p1', payment: { method: 'credit_card' }, status: 'paid', total: 3990 }),
    reservar: async () => true,
    enviar: async () => true,
  }
  assert.deepEqual(await solicitarEstorno(base), ['em_processamento', 202])
  assert.deepEqual(
    await solicitarEstorno({ ...base, consultar: async () => ({ ...(await base.consultar()), status: 'refunded' }), reservar: () => assert.fail() }),
    ['ja_estornado_na_efi_aguardando_conciliacao', 409]
  )
  assert.deepEqual(
    await solicitarEstorno({ ...base, consultar: async () => ({ ...(await base.consultar()), status: 'contested' }), reservar: () => assert.fail() }),
    ['cobranca_contestada_requer_conciliacao', 409]
  )
  assert.deepEqual(await solicitarEstorno({ ...base, enviar: async () => false }), ['envio_requer_conciliacao', 409])
  assert.deepEqual(await solicitarEstorno({ ...base, enviar: async () => { throw Error('rede') } }), ['envio_requer_conciliacao', 503])

  const cardFn = read('homologacao', 'bloco2', 'supabase', 'functions', 'obrix-hml-reembolso-cartao', 'index.ts')
  assert.ok(cardFn.includes('const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i'))
  assert.ok(cardFn.includes("if (!clientId || !clientSecret) return resposta('autenticacao_efi_indisponivel', 503)"))
})

// --- A1/A2/A3/A4/M2/M3 (Bloco 2): Migração SQL consolidada ---
test('A1/A2/A3/A4/M2/M3 B2: migração SQL consolidada cobre reversão em trial, cartão, multi-operador, Pix múltiplas, simulado e legado', () => {
  const sql = read('homologacao', 'bloco2', 'supabase', '20261205203035_auditoria_bloco2_consolidacao.sql')
  // M2: helper padronizado de simulado
  assert.ok(sql.includes('create or replace function private.obrix_hml_eh_simulado(p_detalhes jsonb)'))
  // A1: preservação de período pago contíguo ao trial vigente
  assert.ok(sql.includes('where r @> a.trial_fim or lower(r) = a.trial_fim'))
  // A3: multi-operador em obrix_hml_reservar_envio_cartao (sem travar no operador_id da reserva inicial)
  assert.ok(sql.includes('add column if not exists envio_operador_id uuid'))
  assert.ok(sql.includes('set envio_em = now(), envio_operador_id = p_operador'))
  assert.equal(sql.includes('and operador_id = p_operador'), false)
  // A2: encerramento automático de solicitações de cartão confirmadas
  assert.ok(sql.includes('create or replace function obrix_admin_hml.concluir_solicitacoes_cartao()'))
  assert.ok(sql.includes("'obrix-hml-concluir-solicitacoes-cartao'"))
  // A4: conciliação administrativa assistida para Pix em múltiplas parcelas
  assert.ok(sql.includes('create or replace function public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text)'))
  assert.ok(sql.includes('grant execute on function public.obrix_hml_pix_conciliar_multiplas(uuid, text) to authenticated;'))
  // M3: tabela privada de pendências para pagamento legado sem fim
  assert.ok(sql.includes('create table if not exists obrix_admin_hml.pendencias_conciliacao'))
  assert.ok(sql.includes("'cancelamento_vencido_com_pagamento_legado_sem_fim'"))
})

// --- A5 (Bloco 2) / M1 (Bloco 1): Permissões do reprocessador ---
test('A5 B2 / M1 B1: reprocessar-hml bloqueia clientes e aceita apenas cron ou admin interno', () => {
  const rep = read('supabase', 'functions', 'efi-cobrancas-reprocessar-hml-20261118', 'index.ts')
  assert.equal(rep.includes("from('perfis')"), false)
  assert.ok(rep.includes('obrix_hml_efi_cron_autorizar'))
  assert.ok(rep.includes('obrix_hml_admin_autorizado'))
  assert.ok(rep.includes("'x-obrix-webhook-hmac': hmac"))
  assert.ok(rep.includes('AbortSignal.timeout(12000)'))
})

// --- A6/M1/M4/B1 (Bloco 2) / A1-A4/M2-M4 (Bloco 1): Emissão, cron e segurança ---
test('A6/M1/M4/B1: emissão bloqueia permanente/concorrência, cron tem janela/timeout, CORS restrito e erros sanitizados', () => {
  for (const fn of ['efi-criar-pix', 'efi-criar-cobranca-link']) {
    const src = read('homologacao', 'bloco1', 'supabase', 'functions', fn, 'index.ts')
    assert.ok(src.includes("assinatura.plano === 'permanente' && assinatura.status === 'ativo'"))
    assert.ok(src.includes(".in('status', ['criado', 'pendente', 'processando'])"))
    assert.ok(src.includes('Já existe uma cobrança em andamento para esta empresa.'))
  }
  for (const fn of ['efi-criar-pix', 'efi-criar-cobranca-link', 'efi-reconciliar-pix', 'efi-reconciliar-cobranca']) {
    const src = read('homologacao', 'bloco1', 'supabase', 'functions', fn, 'index.ts')
    assert.equal(src.includes("'Access-Control-Allow-Origin': '*'"), false)
    assert.equal(src.includes("'Access-Control-Allow-Origin':'*'"), false)
    assert.ok(src.includes('corsHeadersFor(req)'))
    assert.ok(src.includes("['proprietario', 'administrador'].includes(String(perfil.papel || ''))"))
  }
  const cronFn = read('homologacao', 'bloco1', 'supabase', 'functions', 'obrix-hml-conciliar-bloco1', 'index.ts')
  assert.ok(cronFn.includes('MAX_PER_RUN = 200'))
  assert.ok(cronFn.includes('POST_SETTLEMENT_WINDOW_DAYS = 90'))
  assert.ok((cronFn.match(/AbortSignal\.timeout\(12000\)/g) || []).length >= 4)
  assert.equal(mapProviderStatus('unpaid'), 'rejeitado')
  assert.equal(confirmedRefunds([{ id: 'd1', valor: '10.00', status: 'DEVOLVIDO' }], 3990).total, 1000)
})

// --- M5 / B2 / B3 (Bloco 2) + A5 (Bloco 1): Realtime e Painel ---
test('M5 B2: obrix-sync-geral-leve não fica travado após focusout com texto preenchido no painel admin', async () => {
  const source = read('obrix-sync-geral-leve-20261108.js')
  const timers = new Map()
  const docListeners = new Map()
  let n = 0, leituras = 0
  const textarea = { tagName: 'TEXTAREA', value: 'rascunho salvo' }
  let activeEl = textarea
  const tela = {
    classList: { contains: () => false },
    contains: el => el === textarea,
    querySelectorAll: () => [textarea],
  }
  const document = {
    hidden: false,
    get activeElement() { return activeEl },
    getElementById: id => ['app', 'assinaturaMain'].includes(id) ? tela : null,
    querySelector: () => null,
    addEventListener(ev, fn) { docListeners.set(ev, fn) },
  }
  const eventos = []
  const canal = { on(_, f, cb) { eventos.push({ f, cb }); return this }, subscribe() { return this } }
  const windowObj = {
    __OBRIX_HML_PROJECT_REF: 'xavwkfgrnowmusbkbiea',
    OBRIX_BACKEND: { profile: async () => ({ empresa_id: 'emp1' }), init: async () => ({ channel: () => canal, rpc: async () => ({ data: true }) }) },
    OBRIX_ASSINATURA: { load: async () => { leituras++ } },
    addEventListener() {},
    dispatchEvent() {},
  }
  vm.runInNewContext(source, {
    window: windowObj, document, navigator: { onLine: true }, CustomEvent: class {},
    setInterval() {}, setTimeout(fn) { timers.set(++n, fn); return n }, clearTimeout: id => timers.delete(id), console,
  })
  await windowObj.OBRIX_SYNC_GERAL.start()
  const ev = eventos.find(e => e.f.table === 'obrix_solicitacoes_assinatura')
  const drainTimers = async () => {
    const batch = [...timers.values()]
    timers.clear()
    for (const fn of batch) await fn()
    await Promise.resolve()
  }
  // 1) Com foco na textarea, evento adia atualização
  ev.cb({ eventType: 'UPDATE' })
  await drainTimers()
  assert.equal(leituras, 0, 'Enquanto campo estiver focado não deve interromper digitação')

  // 2) Ao sair do campo (focusout), mesmo com textarea.value preenchido, deve retomar refresh
  activeEl = null
  docListeners.get('focusout')({ target: textarea })
  await drainTimers()
  await drainTimers()
  assert.equal(leituras, 1, 'Após focusout deve retomar sincronização mesmo se houver texto no campo')
})

test('M5 B2 / A5 B1: obrix-realtime-sync.js recarrega assinatura em eventos de obrix_solicitacoes_assinatura da própria empresa', async () => {
  const rt = read('obrix-realtime-sync.js')
  let handler = null, assLoads = 0
  const timers = []
  const windowObj = {
    OBRIX_BACKEND: {
      init: async () => ({ channel: () => ({ on: (_e, _c, cb) => { handler = cb; return { subscribe: () => ({}) } } }) }),
      profile: async () => ({ empresa_id: 'emp-1' }),
    },
    OBRIX_ASSINATURA: { load: async () => { assLoads++ } },
    loadAll: async () => {},
  }
  vm.runInNewContext(rt, {
    window: windowObj,
    document: { readyState: 'complete', addEventListener() {} },
    console: { warn() {} },
    setTimeout: fn => { timers.push(fn); return timers.length },
    clearTimeout() {},
  })
  await timers.shift()()
  handler({ table: 'obrix_solicitacoes_assinatura', new: { empresa_id: 'emp-2' } })
  assert.equal(timers.length, 0)
  handler({ table: 'obrix_solicitacoes_assinatura', new: { empresa_id: 'emp-1' } })
  while (timers.length) await timers.shift()()
  assert.equal(assLoads, 1)
})

test('B2/B3/A4 B2: obrix-assinaturas-main.js inclui boleto direto/cartão, pré-valida referência e oferece conciliação Pix múltiplas', () => {
  const ui = read('obrix-assinaturas-main.js')
  assert.ok(ui.includes(".in('metodo',['boleto','cartao']).in('provedor_recurso_tipo',['payment_link','payment'])"))
  assert.ok(ui.includes('obrix_hml_pix_conciliar_multiplas'))
  assert.ok(ui.includes('ja_estornado_na_efi_aguardando_conciliacao'))
  assert.ok(ui.includes('/^[A-Z0-9][A-Z0-9._/-]{5,99}$/'))
})

test('Contrato financeiro preservado: pixReceipt com devoluções e chargeReceipt', () => {
  const txid = 'obrix' + 'a'.repeat(30)
  const e2e = 'E' + '9'.repeat(31)
  const p = { id: 'pag-1', valor: '39.90', moeda: 'BRL', metodo: 'pix', provedor_preferencia_id: txid, provedor_pagamento_id: '777' }
  const rPix = pixReceipt(p, { txid, chave: 'chave-hml', status: 'CONCLUIDA', valor: { original: '39.90' }, pix: [{ txid, valor: '39.90', horario: '2026-12-05T10:00:00Z', endToEndId: e2e }] }, 'chave-hml')
  assert.equal(rPix.p_centavos, 3990)
  const rDev = pixReceipt(p, { txid, chave: 'chave-hml', status: 'CONCLUIDA', valor: { original: '39.90' }, pix: [{ txid, valor: '39.90', horario: '2026-12-05T10:00:00Z', endToEndId: e2e, devolucoes: [{ id: 'dev1', status: 'DEVOLVIDO', valor: '10.00' }] }] }, 'chave-hml')
  assert.equal(rDev.refund, true)
  assert.equal(rDev.refunds[0].centavos, 1000)
  const rCob = chargeReceipt({ ...p, metodo: 'cartao' }, { charge_id: 777, custom_id: 'obrix_hml_pag-1', status: 'paid', total: 3990, payment: { method: 'credit_card', paid_value: 3990 } })
  assert.equal(rCob.p_centavos, 3990)
})

import './ressalvas-finais.mjs'
