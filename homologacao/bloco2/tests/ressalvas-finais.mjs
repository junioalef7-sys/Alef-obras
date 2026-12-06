import assert from 'node:assert/strict'
import test from 'node:test'
import fs from 'node:fs'
import path from 'node:path'
import vm from 'node:vm'
import { createHash, timingSafeEqual } from 'node:crypto'
import { stripTypeScriptTypes } from 'node:module'
import { corsHeadersFor } from '../supabase/functions/_shared/cors-hml.mjs'

const root = path.resolve(import.meta.dirname, '../../..')
const read = file => fs.readFileSync(path.join(root, file), 'utf8').replace(/\r\n/g, '\n')
const hml = 'https://xavwkfgrnowmusbkbiea.supabase.co'
const preview = 'https://obrix-restauracao-app-isolado-20261118-teste-obrix3.vercel.app'
const pix = 'https://pix-h.api.efipay.com.br'
const cobrancas = 'https://cobrancas-h.api.efipay.com.br'
const sha = (algorithm, value) => createHash(algorithm).update(value).digest('hex')
const folders = ['supabase/functions', 'homologacao/bloco1/supabase/functions', 'homologacao/bloco2/supabase/functions']
const entries = folders.flatMap(dir => fs.readdirSync(path.join(root, dir), {recursive:true})
  .map(file => file.replaceAll('\\', '/')).filter(file => /\/index\.ts(?:\.in)?$/.test(file))
  .map(file => dir + '/' + file))
const finance = entries.filter(file => !file.includes('obrix-delete-account'))
const archive = 'homologacao/bloco2/supabase/arquivo-hml/'
const source = slug => read(finance.find(file => file.includes('/' + slug + '/')))

test('N1 • Todas as chamadas literais das funções e referências dos dois blocos têm DDL', () => {
  const ddl = read(archive + 'definicoes-financeiras-hml.sql')
  const catalog = JSON.parse(read(archive + 'catalogo-20261205.json'))
  const routines = new Set(catalog.rotinas.map(r => r.esquema + '.' + r.rotina))
  const tables = new Set(catalog.tabelas.map(t => t.esquema + '.' + t.tabela))
  assert.equal(routines.size, 40)
  assert.equal(tables.size, 21)
  const sql = ['homologacao/bloco1/supabase', 'homologacao/bloco2/supabase'].flatMap(dir =>
    fs.readdirSync(path.join(root, dir), {recursive:true}).filter(f => f.endsWith('.sql')).map(f => read(dir + '/' + f))).join('\n')
  for (const [, name] of sql.matchAll(/\b((?:obrix_admin_hml|private|public)\.[a-z_0-9]+)/gi)) {
    assert.ok(routines.has(name) || tables.has(name), name)
  }
  for (const dir of folders) {
    for (const file of fs.readdirSync(path.join(root, dir), {recursive:true}).filter(f => /\.(?:ts|ts\.in|mjs)$/.test(f))) {
      const code = read(dir + '/' + file)
      for (const [, name] of code.matchAll(/\.rpc\(\s*['"](obrix_\w+)['"]/g)) {
        if (file.replaceAll('\\', '/').startsWith('obrix-delete-account/') && name === 'obrix_consultar_exclusao_v1') {
          assert.match(read('database/obrix_hml_journal_exclusao_retomavel_20261116.sql'), /create or replace function obrix_seg_hml_20261116\.obrix_consultar_exclusao_v1\(/i)
        } else assert.ok(routines.has('public.' + name), name)
      }
      for (const [, table] of code.matchAll(/\.from\(\s*['"](\w+)['"]/g)) assert.ok(tables.has('public.' + table), table)
    }
  }
  for (const t of catalog.tabelas) {
    assert.equal(t.rls, true, t.tabela)
    const begin = ddl.indexOf('CREATE TABLE ' + t.esquema + '.' + t.tabela + ' (')
    assert.notEqual(begin, -1)
    assert.equal(sha('md5', ddl.slice(begin, ddl.indexOf('\n\n', begin) + 1)), t.md5_definicao, t.tabela)
  }
  for (const f of catalog.rotinas) {
    const begin = ddl.indexOf('CREATE OR REPLACE FUNCTION ' + f.esquema + '.' + f.rotina + '(')
    assert.notEqual(begin, -1, f.rotina)
    const end = ddl.indexOf('\n;\nALTER FUNCTION ', begin)
    assert.ok(end > begin, f.rotina)
    const definition = ddl.slice(begin, end + 1)
    assert.equal(sha('md5', definition), f.md5_definicao, f.rotina)
    assert.equal(/SECURITY DEFINER/i.test(definition), f.security_definer, f.rotina)
    assert.ok(f.permissoes)
  }
})

// Executa os handlers originais em memória. Somente os adaptadores Deno, banco e rede são locais.
function handler(slug, override = {}) {
  const code = stripTypeScriptTypes(source(slug).replace(/^import .*$/gm, ''))
  let serve
  const settings = {
    SUPABASE_URL: hml, EFI_PIX_BASE_URL: pix, EFI_COBRANCAS_BASE_URL: cobrancas,
    EFI_COBRANCAS_WEBHOOK_HMAC: 'x'.repeat(40), OBRIX_HML_EFI_PIX_RELAY_HMAC_KEY: 'x'.repeat(40),
  }
  const unexpected = () => assert.fail('Chamada externa bloqueada no teste')
  const Deno = {
    env: {get: key => settings[key] ?? 'fixture'},
    serve: fn => { serve = fn },
    createHttpClient: () => ({close() {}}),
  }
  vm.runInNewContext(code, {
    Deno, Response, Request, URL, URLSearchParams, TextDecoder, TextEncoder, AbortSignal,
    crypto, timingSafeEqual, corsHeadersFor, btoa, atob, console: {error() {}, warn() {}},
    fetch: unexpected, createClient: unexpected, ...override,
  }, {filename: slug})
  return serve
}

for (const slug of ['obrix-hml-pix-webhook-inbox-20261119','efi-cobrancas-webhook-hml-20261118']) {
  test('N2/N5 • ' + slug + ' interrompe o stream no byte 32769, mesmo sem Content-Length', async () => {
    const serve = handler(slug)
    const headers = {'x-obrix-webhook-hmac':'x'.repeat(40)}
    const url = hml + '/functions/v1/' + slug
    let reads = 0, cancelled = false
    const stream = new ReadableStream({
      pull(controller) {
        reads++
        if (reads > 2) return controller.close()
        controller.enqueue(new Uint8Array(reads === 1 ? 32768 : 1))
      },
      cancel() { cancelled = true },
    }, {highWaterMark:0})
    const req = new Request(url, {method:'POST',headers,body:stream,duplex:'half'})
    assert.equal(req.headers.has('content-length'), false)
    assert.equal((await serve(req)).status, 413)
    assert.equal(cancelled, true)
    assert.equal(reads, 2)
    assert.equal(stream.locked, false)
    const boundary = new Request(url,{method:'POST',headers,body:new Uint8Array(32768)})
    assert.equal((await serve(boundary)).status, slug.includes('pix') ? 401 : 400)
    const declared = new Request(url,{method:'POST',headers:{...headers,'content-length':'32769'},body:'a'})
    assert.equal((await serve(declared)).status,413)
  })
}

test('N2 • As chamadas HTTP financeiras recusam redirecionamentos e impõem prazo', () => {
  let total = 0
  for (const file of finance) {
    const code = read(file)
    stripTypeScriptTypes(code)
    const calls = code.split(/\bfetch\s*\(/)
    const op = code.match(/const op = .*?=> \(\{.*?\}\)/)?.[0]
    for (const tail of calls.slice(1)) {
      const options = tail.includes('PIX+path,init)') && tail.startsWith('PIX+path,init)')
        ? code.slice(code.indexOf('const init'), code.indexOf('const response=await fetch'))
        : /^[^\n]*,\s*op\(/.test(tail.split('\n')[0]) ? op : tail.split(/\n\s*\}\)|\}\)\s*;?(?:\n|const|$)/)[0]
      assert.match(options, /redirect:\s*['"]error['"]/, file)
      assert.match(options, /signal:\s*AbortSignal\.timeout\((?:12000|15000)\)/, file)
      total++
    }
  }
  assert.ok(total >= 35)
  const webhook = 'efi-cobrancas-webhook-hml-20261118/index.ts'
  assert.equal(sha('sha256',read(folders[0]+'/'+webhook)), sha('sha256',read(folders[1]+'/'+webhook)))
})

for (const slug of ['obrix-hml-devolucao-pix','obrix-hml-diagnostico-devolucao','obrix-hml-executar-devolucao-mensal',
  'obrix-efi-oauth-probe-hml-20261118','obrix-efi-pix-simulacao-hml-20261119','obrix-efi-preflight-hml-20261118']) {
  test('N3 • ' + slug + ' aceita somente a origem de homologação e o desenvolvimento local', async () => {
    assert.doesNotMatch(source(slug), /['"]Access-Control-Allow-Origin['"]\s*:\s*['"]\*['"]/i)
    const serve = handler(slug)
    const check = (origin, method) => serve(new Request(hml, {method,headers:{Origin:origin}}))
    for (const origin of ['https://evil.example',preview+'.evil.example','null','https://outro-obrix3.vercel.app']) {
      for (const method of ['POST','OPTIONS']) {
        const response = await check(origin, method)
        assert.equal(response.status,403)
        assert.equal(response.headers.get('access-control-allow-origin'),null)
      }
    }
    for (const origin of [preview,'http://localhost:5173','http://127.0.0.1:3000']) {
      const response = await check(origin,'OPTIONS')
      assert.equal(response.status,204)
      assert.equal(response.headers.get('access-control-allow-origin'), origin)
      assert.equal(response.headers.get('vary'),'Origin')
    }
    assert.equal((await check(preview,'POST')).status,401)
  })
}
test('N3 • Política CORS equivalente nos dois pacotes', () => {
  assert.equal(read(folders[0]+'/_shared/cors-hml.mjs'),read(folders[2]+'/_shared/cors-hml.mjs'))
})

const migration = prefix => {
  const dir = 'homologacao/bloco2/supabase'
  return read(dir + '/' + fs.readdirSync(path.join(root,dir)).find(name => name.startsWith(prefix)))
}
test('N4 • Proprietário da empresa, plano elegível e pagamento aplicado', () => {
  const sql = migration('20261206084708')
  assert.match(sql,/tipo = 'reembolso' or a\.status = 'ativo'/)
  assert.match(sql,/pg\.status = 'aprovado' and pg\.aplicado_em is not null and pg\.revertido_em is null/)
  assert.equal(sql.match(/p\.papel = 'proprietario'/g).length,2)
  assert.equal(sql.match(/p\.empresa_id = obrix_solicitacoes_assinatura\.empresa_id/g).length,2)
})
test('N5 • Inbox dos planos exige vínculo com a série HML, valor e simulação sem ativar acesso', () => {
  const sql = migration('20261205203246')
  assert.match(sql,/md5\(prosrc\).*16b6247bf2d75cad6b614c24b33d6803/)
  assert.match(sql,/p\.valor=p_valor AND p\.provedor_preferencia_id=p_txid/)
  assert.match(sql,/"serie":"bloco1-hml-v1","homologacao_teste":true/)
  assert.match(sql,/NOT private\.obrix_hml_eh_simulado\(p\.detalhes\)/)
  assert.match(sql,/'ativar_assinatura', false/)
  assert.match(sql,/'assinatura_ativada',false/)
})
test('N5 • O fluxo legado mantém a classificação canônica de simulação', () => {
  assert.match(migration('20261205203719'),/private\.obrix_hml_eh_simulado\(pg\.detalhes\)/)
  const current = migration('20261206084708')
  assert.match(current,/return private\.obrix_hml_eh_simulado\(p_detalhes\)/)
  assert.match(current,/obrix_admin_hml\.simulacao_legada\(pg\.detalhes\)/)
})
test('N5 • Conciliação múltipla requer duas devoluções distintas e soma integral', () => {
  const sql = migration('20261205203035')
  assert.match(sql,/count\(distinct f\.devolucao_id\)/)
  assert.match(sql,/quantidade < 2 or soma is distinct from p.valor \* 100/)
})
test('N5 • A rotina de conciliação para em 200 linhas, inclusive sem identificadores', async () => {
  let batches = 0
  const query = {
    select(){return this},eq(){return this},contains(){return this},or(){return this},gt(){return this},order(){return this},
    limit(size) {
      batches++
      assert.ok(batches <= 4)
      return {data:Array.from({length:size},(_,id)=>({id,metodo:'pix'}))}
    },
  }
  const admin = {rpc:async()=>({data:true}),from:()=>query}
  const serve = handler('obrix-hml-conciliar-bloco1',{createClient:()=>admin})
  const response = await serve(new Request(hml, {method:'POST',headers:{'x-obrix-hml-cron-token':'a'.repeat(64)},body:'{"acao":"conferir"}'}))
  assert.equal(response.status,200)
  const body = await response.json()
  assert.equal(body.ignorados_sem_identificador,200)
  assert.equal(body.limite_atingido,true)
  assert.equal(batches,4)
})

// A requisição entra pelo handler completo. O banco e o sandbox são adaptadores em memória.
for (const slug of ['efi-criar-pix', 'efi-criar-cobranca-link']) {
  const isPix = slug === 'efi-criar-pix'
  async function exercise(http, previous) {
    const requestId = '22222222-2222-4222-8222-222222222222'
    const userId = source(slug).match(/'([0-9a-f-]{36})'/)?.[1]
    assert.ok(userId)
    const base = isPix ? 'bloco1:'+userId+':mensal:'+requestId : 'empresa:boleto:mensal:bloco1_direto_'+requestId
    const history = previous ? {id:'anterior', idempotency_key:base,status:'rejeitado',detalhes:{httpStatus:previous}} : null
    const inserted = [], updates = [], requests = []
    const admin = {
      auth:{getUser:async()=>({data:{user:{id:userId}}})},
      from(table) {
        const one = {perfis:{empresa_id:'empresa',papel:'proprietario'},assinaturas:{id:'assinatura',plano:'teste',status:'teste'},
          planos_assinatura:{codigo:'mensal',valor:39.9},pagamentos_assinatura:{id:requestId}}
        const query = {
          select(){return this},eq(){return this},contains(){return this},in(){return this},order(){return this},
          insert(row){inserted.push(row);return this},
          update(row){updates.push(row);return this},
          single:async()=>({data:one[table]}),maybeSingle:async()=>({data:history}),
          limit:async()=>({data:[]}),
          then(resolve){resolve({data:history ? [history] : []})},
        }
        return query
      },
    }
    const serve = handler(slug,{createClient:()=>admin,fetch:async(url,options)=>{
      requests.push({url,options})
      if (requests.length===1) return Response.json({access_token:'fixture-local'})
      if (http==='timeout') throw new DOMException('Prazo esgotado','TimeoutError')
      return Response.json({code:http},{status:http})
    }})
    const payload = {requestId,serie:'bloco1-hml-v1',plano:'mensal',metodo:isPix?'pix':'boleto',forma:'direto'}
    const response = await serve(new Request(hml,{method:'POST',headers:{Authorization:'Bearer fixture',Origin:preview},body:JSON.stringify(payload)}))
    for (const {url,options} of requests) {
      assert.equal(new URL(url).origin,isPix ? pix : cobrancas)
      assert.equal(options.redirect,'error')
      assert.ok(options.signal instanceof AbortSignal)
    }
    return {inserted,updates,requests,status:response.status,base}
  }
  test('N5 • ' + slug + ' só volta a emitir após recusa 400/422 sem referência', async () => {
    for (const status of [400,422]) {
      const r = await exercise(status,status)
      assert.equal(r.requests.length,2)
      assert.equal(r.inserted[0].idempotency_key,r.base+':retry:anterior')
      assert.equal(r.updates[0].status,'rejeitado')
      assert.equal(r.updates[0].detalhes.httpStatus,status)
    }
    for (const status of [401,409,429,500,503,'timeout']) {
      const r = await exercise(503,status)
      assert.equal(r.inserted.length,0)
      assert.equal(r.requests.length,0)
    }
  })
  test('N5 • ' + slug + ' mantém falha incerta em processamento para conciliação', async () => {
    for (const code of [500,503,'timeout']) {
      const r = await exercise(code)
      assert.equal(r.requests.length,2)
      assert.equal(r.inserted.length,1)
      assert.equal(r.updates.length,1)
      assert.equal(r.status,code==='timeout'?503:502)
      assert.equal(r.updates[0].status,'processando')
      assert.equal(r.updates[0].detalhes.serie,'bloco1-hml-v1')
      if (isPix) assert.match(r.updates[0].provedor_preferencia_id,/^obrix[0-9a-f]{30}$/)
    }
  })
}
