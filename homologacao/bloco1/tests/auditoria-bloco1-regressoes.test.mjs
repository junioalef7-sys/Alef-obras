import assert from 'node:assert/strict'
import test from 'node:test'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { fileURLToPath } from 'node:url'
import { mapProviderStatus, pixReceipt, chargeReceipt } from '../supabase/functions/_shared/recebimento.mjs'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const root = path.resolve(__dirname, '..', '..', '..')
const read = (...parts) => fs.readFileSync(path.join(root, ...parts), 'utf8').replace(/\r\n/g, '\n')

// --- C1: Isolamento efetivo HML -> Produção em obrix-android-inicial ---
test('C1: .vercelignore exclui homologacao/bloco1/ e obrix-android-inicial/', () => {
  const lines = read('.vercelignore').split('\n').map(s => s.trim()).filter(Boolean)
  assert.ok(lines.includes('homologacao/bloco1/'))
  assert.ok(lines.includes('obrix-android-inicial/'))
})

test('C1: obrix-android-inicial/obrix-backend-adapter.js bloqueia preview sem HML e recusa resposta de produção', async () => {
  const adapter = read('obrix-android-inicial', 'obrix-backend-adapter.js')
  const run = (host, ref, respUrl) => {
    const requests = [], clients = []
    const windowObj = {
      location: { hostname: host },
      __OBRIX_HML_PROJECT_REF: ref,
      addEventListener() {},
      supabase: { createClient: (url, key) => { clients.push({ url, key }); return { auth: { onAuthStateChange() {} } } } },
    }
    vm.runInNewContext(adapter, {
      window: windowObj,
      navigator: { onLine: true },
      document: { getElementById: () => null, documentElement: { dataset: {} } },
      localStorage: { getItem: () => null, setItem() {} },
      fetch: async url => { requests.push(url); return { ok: true, json: async () => ({ url: respUrl, publishableKey: 'pk' }) } },
      URL,
      CustomEvent: class {},
    }, { timeout: 3000 })
    return { init: () => windowObj.OBRIX_BACKEND.init(), requests, clients }
  }

  const noRef = run('obrix-restauracao-app-isolado-xyz-obrix3.vercel.app', '', 'https://gnvclctqnwxnjxydzhwc.supabase.co')
  await assert.rejects(noRef.init(), /Prévia de testes bloqueada/)
  assert.equal(noRef.requests.length, 0)

  const forgedProd = run('obrix-restauracao-app-isolado-xyz-obrix3.vercel.app', 'xavwkfgrnowmusbkbiea', 'https://gnvclctqnwxnjxydzhwc.supabase.co')
  await assert.rejects(forgedProd.init(), /configuração aponta para outro banco/)
  assert.equal(forgedProd.clients.length, 0)

  const validHml = run('obrix-restauracao-app-isolado-xyz-obrix3.vercel.app', 'xavwkfgrnowmusbkbiea', 'https://xavwkfgrnowmusbkbiea.supabase.co')
  await validHml.init()
  assert.equal(validHml.clients[0]?.url, 'https://xavwkfgrnowmusbkbiea.supabase.co')
})

// --- C2: Unificação do webhook de cobranças entre supabase/functions e homologacao/bloco1 ---
test('C2: webhook de cobranças e _shared/recebimento.mjs são idênticos nas duas árvores e sem fallback legado', () => {
  const w1 = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-cobrancas-webhook-hml-20261118', 'index.ts')
  const w2 = read('supabase', 'functions', 'efi-cobrancas-webhook-hml-20261118', 'index.ts')
  assert.equal(w1, w2, 'As duas cópias de efi-cobrancas-webhook-hml-20261118/index.ts devem ser idênticas')
  assert.equal(w1.includes('obrix_hml_aplicar_pagamento_assinatura'), false, 'Webhook HML não deve invocar função legada de ativação')
  assert.ok(w1.includes('syncCharge('))

  const r1 = read('homologacao', 'bloco1', 'supabase', 'functions', '_shared', 'recebimento.mjs')
  const r2 = read('supabase', 'functions', '_shared', 'recebimento.mjs')
  assert.equal(r1, r2, 'As duas cópias de _shared/recebimento.mjs devem ser idênticas')
})

// --- C3: Segurança dos webhooks e remoção de código morto inseguro ---
test('C3: código morto de derivação HMAC via service_role e x-skip-mtls-checking foi removido', () => {
  const criarPix = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-criar-pix', 'index.ts')
  const criarCob = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-criar-cobranca-link', 'index.ts')
  for (const forbidden of ['derivedWebhookHmac', 'OBRIX_EFI_WEBHOOK_V1', 'x-skip-mtls-checking', 'ensureWebhook']) {
    assert.equal(criarPix.includes(forbidden), false, `efi-criar-pix não deve conter ${forbidden}`)
  }
  assert.equal(criarCob.includes('OBRIX_EFI_COBRANCAS_WEBHOOK_V1'), false, 'efi-criar-cobranca-link não deve derivar HMAC da service_role')
})

test('C3: webhook de cobranças valida tamanho máximo, formato de token, segredo >= 32, header HMAC e timeout', () => {
  const wh = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-cobrancas-webhook-hml-20261118', 'index.ts')
  assert.ok(wh.includes('MAX_BODY = 32768'))
  assert.ok(wh.includes('status: 413'))
  assert.ok(wh.includes('TOKEN_RE = /^[A-Za-z0-9._-]{8,320}$/'))
  assert.ok(wh.includes('secret.length < 32'))
  assert.ok(wh.includes("req.headers.get('x-obrix-webhook-hmac')"))
  assert.ok(wh.includes('AbortSignal.timeout(12000)'))
})

test('C3: webhook Pix inbox aceita eventos do Bloco 1 (R$ 39,90 / R$ 399,00) mantendo fail-closed e sem ativar plano', () => {
  const pixWh = read('supabase', 'functions', 'obrix-hml-pix-webhook-inbox-20261119', 'index.ts')
  assert.ok(pixWh.includes('secret.length<32'))
  assert.ok(pixWh.includes('assinaturas_ativadas:0'))
  assert.ok(pixWh.includes('/^obrix[0-9a-f]{30}$/'))
  assert.ok(pixWh.includes('/^E[a-zA-Z0-9]{31}$/'))
})

// --- A1: Recuperação de falha na emissão e preservação de detalhes.serie ---
test('A1: funções de emissão preservam serie em erros, permitem :retry: quando rejeitado sem ID no provedor e blindam pagador fictício', () => {
  const criarPix = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-criar-pix', 'index.ts')
  const criarCob = read('homologacao', 'bloco1', 'supabase', 'functions', 'efi-criar-cobranca-link', 'index.ts')
  assert.ok(criarPix.includes('`${baseRequestId}:retry:${existente.id}`'))
  assert.ok(criarCob.includes('`${baseKey}:retry:${existente.id}`'))
  assert.ok(criarCob.includes("if (direct && !base.includes('cobrancas-h.api.efipay.com.br'))"))
  assert.equal(criarCob.includes('Homologacao permite apenas boleto nesta rota.'), false)
  // Todos os updates de rejeitado preservam bloco1-hml-v1 quando integral
  const pixRejectMatches = criarPix.match(/status:\s*'rejeitado'[\s\S]{0,200}serie:\s*'bloco1-hml-v1'/g) || []
  assert.equal(pixRejectMatches.length, 2)
  const cobRejectMatches = criarCob.match(/status:\s*'rejeitado'[\s\S]{0,200}serie:\s*'bloco1-hml-v1'/g) || []
  assert.equal(cobRejectMatches.length, 2)
})

// --- A2: Bloqueio contra múltiplas cobranças pendentes simultâneas e contra cobrança em plano permanente ---
test('A2: emissão Bloco 1 verifica cobranças pendentes simultâneas da empresa e bloqueia emissão para permanente ativo', () => {
  for (const fn of ['efi-criar-pix', 'efi-criar-cobranca-link']) {
    const src = read('homologacao', 'bloco1', 'supabase', 'functions', fn, 'index.ts')
    assert.ok(src.includes(".in('status', ['criado', 'pendente', 'processando'])"), `${fn} deve checar cobranças abertas`)
    assert.ok(src.includes('Já existe uma cobrança em andamento para esta empresa.'), `${fn} deve bloquear emissão paralela com 409`)
    assert.ok(src.includes("assinatura.plano === 'permanente' && assinatura.status === 'ativo'"), `${fn} deve impedir cobrança em plano permanente`)
  }
})

// --- A3: Reversão dedicada do Bloco 1 e proteção incondicional das permanentes ---
test('A3: bloco1_hml_estado.sql usa private.obrix_hml_reverter_v1 própria, protege permanentes incondicionalmente e filtra pagamentos vigentes', () => {
  const sql = read('homologacao', 'bloco1', 'supabase', 'bloco1_hml_estado.sql')
  assert.equal(sql.includes('obrix_reverter_pagamento_assinatura_hml_ensaio'), false, 'Não deve depender da rotina de ensaio')
  assert.ok(sql.includes('create or replace function private.obrix_hml_reverter_v1('))
  assert.ok(sql.includes('from private.obrix_hml_liquidacoes_v1 where pagamento_id = p_id'))
  assert.ok(sql.includes("if v_ass.plano = 'permanente' then"))
  assert.ok(sql.includes('and p.periodo_concedido_fim > v_agora'))
  assert.ok(sql.includes('revoke all on function private.obrix_hml_reverter_v1(uuid, uuid, text) from public, anon, authenticated;'))
})

// --- A4: Cron escalável, timeouts no Pix e migrações SQL idempotentes ---
test('A4: cron limita janela temporal, aplica MAX_PER_RUN, timeout no Pix e loga falhas sem expor segredos', () => {
  const cronFn = read('homologacao', 'bloco1', 'supabase', 'functions', 'obrix-hml-conciliar-bloco1', 'index.ts')
  assert.ok(cronFn.includes('MAX_PER_RUN = 200'))
  assert.ok(cronFn.includes('POST_SETTLEMENT_WINDOW_DAYS = 90'))
  assert.ok(cronFn.includes('atualizado_em.gte.'))
  assert.ok((cronFn.match(/AbortSignal\.timeout\(12000\)/g) || []).length >= 4)
  assert.ok(cronFn.includes('console.error(\'obrix-hml-conciliar-bloco1: falha na conciliação\''))
})

test('A4: scripts SQL do Bloco 1 são idempotentes', () => {
  const liq = read('homologacao', 'bloco1', 'supabase', 'bloco1_hml_liquidacao.sql')
  const est = read('homologacao', 'bloco1', 'supabase', 'bloco1_hml_estado.sql')
  const cron = read('homologacao', 'bloco1', 'supabase', 'bloco1_hml_cron.sql')
  assert.ok(liq.includes('create table if not exists private.obrix_hml_liquidacoes_v1'))
  assert.ok(liq.includes('create or replace function public.obrix_hml_liquidar_v1('))
  assert.ok(est.includes('create or replace function public.obrix_hml_estado_efi_v1('))
  assert.ok(cron.includes('perform cron.unschedule(existing_jobid)'))
})

// --- A5: Cancelamento programado consistente, Realtime e painel HML sincronizados ---
test('A5: obrix_hml_liquidar_v1 limpa cancelamento programado ao renovar/reativar', () => {
  const liq = read('homologacao', 'bloco1', 'supabase', 'bloco1_hml_liquidacao.sql')
  assert.ok(liq.includes("column_name='cancelar_ao_vencimento'"))
  assert.ok(liq.includes("column_name='cancelamento_programado_em'"))
})

test('A5: obrix-realtime-sync.js sincroniza OBRIX_ASSINATURA.load() para a própria empresa e ignora outra empresa', async () => {
  const rt = read('obrix-realtime-sync.js')
  let changeHandler = null
  let assLoads = 0
  let globalLoads = 0
  const windowObj = {
    OBRIX_BACKEND: {
      init: async () => ({
        channel: () => ({
          on: (_ev, _cfg, cb) => { changeHandler = cb; return { subscribe: () => ({}) } },
        }),
      }),
      profile: async () => ({ empresa_id: 'emp-A' }),
    },
    OBRIX_ASSINATURA: { load: async () => { assLoads++ } },
    loadAll: async () => { globalLoads++ },
  }
  const timers = []
  vm.runInNewContext(rt, {
    window: windowObj,
    document: { readyState: 'complete', addEventListener() {} },
    console: { warn() {} },
    setTimeout: (fn) => { timers.push(fn); return timers.length },
    clearTimeout: () => {},
  })
  // Inicia start()
  assert.equal(timers.length, 1)
  await timers.shift()()
  assert.equal(typeof changeHandler, 'function')

  // Evento de OUTRA empresa deve ser ignorado
  changeHandler({ table: 'assinaturas', new: { empresa_id: 'emp-B' } })
  assert.equal(timers.length, 0)

  // Evento de assinaturas da própria empresa dispara OBRIX_ASSINATURA.load() e loadAll()
  changeHandler({ table: 'assinaturas', new: { empresa_id: 'emp-A' } })
  assert.equal(timers.length, 2)
  while (timers.length) await timers.shift()()
  assert.equal(assLoads, 1)
  assert.equal(globalLoads, 1)
})

test('A5: obrix-assinaturas-main.js suporta verificação do Bloco 1, boleto direto/cartão e recarga da assinatura', () => {
  const ui = read('obrix-assinaturas-main.js')
  assert.ok(ui.includes("'Verificar pagamento no sandbox'"))
  assert.ok(ui.includes(".in('metodo',['boleto','cartao']).in('provedor_recurso_tipo',['payment_link','payment'])"))
  assert.ok(ui.includes('if(r.data.aplicado){'))
})

// --- M1: Permissão administrativa restrita em efi-cobrancas-reprocessar-hml-20261118 ---
test('M1: reprocessar-hml não libera fila global para perfis de clientes e usa header HMAC + timeout', () => {
  const rep = read('supabase', 'functions', 'efi-cobrancas-reprocessar-hml-20261118', 'index.ts')
  assert.equal(rep.includes("from('perfis')"), false, 'Não deve autorizar por papel de empresa cliente')
  assert.ok(rep.includes('obrix_hml_efi_cron_autorizar'))
  assert.ok(rep.includes('obrix_hml_admin_autorizado'))
  assert.ok(rep.includes("'x-obrix-webhook-hmac': hmac"))
  assert.ok(rep.includes('AbortSignal.timeout(12000)'))
})

// --- M2: Validação de papel e CORS restrito nas 4 funções do Bloco 1 ---
test('M2: 4 funções do Bloco 1 exigem papel proprietario/administrador e não usam Access-Control-Allow-Origin *', () => {
  for (const fn of ['efi-criar-pix', 'efi-criar-cobranca-link', 'efi-reconciliar-pix', 'efi-reconciliar-cobranca']) {
    const src = read('homologacao', 'bloco1', 'supabase', 'functions', fn, 'index.ts')
    assert.equal(src.includes("'Access-Control-Allow-Origin': '*'"), false, `${fn} não deve usar CORS *`)
    assert.equal(src.includes("'Access-Control-Allow-Origin':'*'"), false, `${fn} não deve usar CORS *`)
    assert.ok(src.includes('corsHeadersFor(req)'), `${fn} deve restringir CORS por origem`)
    assert.ok(src.includes("['proprietario', 'administrador'].includes(String(perfil.papel || ''))"), `${fn} deve validar perfil.papel`)
  }
})

// --- M3: Mapeamento consistente de status (unpaid -> rejeitado, case-insensitive) ---
test('M3: mapProviderStatus e obrix_hml_estado_efi_v1 normalizam case e mapeiam unpaid para rejeitado', () => {
  assert.equal(mapProviderStatus('unpaid'), 'rejeitado')
  assert.equal(mapProviderStatus('UNPAID'), 'rejeitado')
  assert.equal(mapProviderStatus('DEVOLVIDO'), 'reembolsado')
  assert.equal(mapProviderStatus('devolvido'), 'reembolsado')
  assert.equal(mapProviderStatus('paid'), 'aprovado')
  assert.equal(mapProviderStatus('CONCLUIDA'), 'aprovado')
  assert.equal(mapProviderStatus('settled'), 'pendente')
  assert.equal(mapProviderStatus('estado_inexistente'), null)
  const sql = read('homologacao', 'bloco1', 'supabase', 'bloco1_hml_estado.sql')
  assert.ok(sql.includes('estado_norm := lower(trim(coalesce(p_estado, \'\')))'))
})

// --- M4: Sanitização de erros HTTP nas funções do Bloco 1 ---
test('M4: funções do Bloco 1 não vazam err.message diretamente na resposta HTTP', () => {
  for (const fn of ['efi-criar-pix', 'efi-criar-cobranca-link', 'efi-reconciliar-pix', 'efi-reconciliar-cobranca']) {
    const src = read('homologacao', 'bloco1', 'supabase', 'functions', fn, 'index.ts')
    assert.equal(src.includes('error: err instanceof Error'), false, `${fn} não deve retornar err.message ao cliente`)
    assert.equal(src.includes('error: message'), false, `${fn} não deve retornar err.message ao cliente`)
  }
})

// --- B1: Vigência de assinatura no obrix-android-inicial/obrix-assinaturas-main.js ---
test('B1: obrix-android-inicial/obrix-assinaturas-main.js exige periodo_fim futuro para planos mensal/anual', () => {
  const androidAss = read('obrix-android-inicial', 'obrix-assinaturas-main.js')
  assert.ok(androidAss.includes('const pagamentoVigente='))
  assert.ok(androidAss.includes('Renovação necessária'))
})

// --- Confirmação de contrato financeiro existente (pixReceipt / chargeReceipt) ---
test('Contrato financeiro: pixReceipt e chargeReceipt mantêm validação integral após refatoração', () => {
  const txid = 'obrix' + 'a'.repeat(30)
  const e2e = 'E' + '9'.repeat(31)
  const p = { id: 'pag-1', valor: '39.90', moeda: 'BRL', metodo: 'pix', provedor_preferencia_id: txid, provedor_pagamento_id: '777' }
  const rPix = pixReceipt(p, { txid, chave: 'chave-hml', status: 'CONCLUIDA', valor: { original: '39.90' }, pix: [{ txid, valor: '39.90', horario: '2026-11-28T12:00:00Z', endToEndId: e2e }] }, 'chave-hml')
  assert.equal(rPix.p_centavos, 3990)
  const rCob = chargeReceipt({ ...p, metodo: 'boleto' }, { charge_id: 777, custom_id: 'obrix_hml_pag-1', status: 'paid', total: 3990, payment: { method: 'banking_billet', paid_value: 3990 } })
  assert.equal(rCob.p_centavos, 3990)
})
