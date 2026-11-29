# OBRIX — Relatório Consolidado das Correções da Auditoria Independente do Bloco 1

- **Data:** 28/11/2026
- **Branch base:** `test/obrix-legal-20261127` (`5964938c78e379e1d42034c64a2971c687b81cf1`)
- **Branch de entrega:** `audit/obrix-bloco1-correcoes-20261128`
- **Escopo:** Correções locais e testes de regressão dos 14 achados confirmados da auditoria técnica independente do Bloco 1 (sem push, sem migrações remotas, sem deploy na Vercel e sem alteração no OBRIX oficial).

---

## 1. Consolidação dos 14 Achados Confirmados e Corrigidos

| ID | Gravidade | Achado Confirmado | Arquivos Envolvidos | Correção Aplicada | Status |
| :---: | :---: | :--- | :--- | :--- | :---: |
| **C1** | Crítica | `obrix-android-inicial/` apontava para `gnvclctqnwxnjxydzhwc.supabase.co` (produção) sem guarda e não constava em `.vercelignore`. | `.vercelignore`, `obrix-android-inicial/obrix-backend-adapter.js`, `obrix-android-inicial/obrix.html` | Excluída `obrix-android-inicial/` em `.vercelignore`, aplicado isolamento *fail-closed* (`urlConfigSegura`/`validarConfigAmbiente`) no adaptador Android e injetado `../obrix-hml-config.js` antes do adaptador no HTML Android. | Corrigido e testado |
| **C2** | Crítica | Divergência entre `supabase/functions/efi-cobrancas-webhook-hml-20261118/index.ts` (versão legada sem `syncCharge`) e `homologacao/bloco1/supabase/functions/efi-cobrancas-webhook-hml-20261118/index.ts`. | `supabase/functions/efi-cobrancas-webhook-hml-20261118/index.ts`, `homologacao/bloco1/supabase/functions/efi-cobrancas-webhook-hml-20261118/index.ts`, `supabase/functions/_shared/recebimento.mjs`, `homologacao/bloco1/supabase/functions/_shared/recebimento.mjs` | Cópias unificadas byte a byte nas duas árvores; removido fallback legado `obrix_hml_aplicar_pagamento_assinatura` (fail-closed fora do Bloco 1). | Corrigido e testado |
| **C3** | Crítica | Código morto derivando HMAC da `SUPABASE_SERVICE_ROLE_KEY` e usando `x-skip-mtls-checking: true`; webhook de cobranças sem limite de corpo/validação de token; webhook Pix incompatível com Bloco 1. | `homologacao/bloco1/supabase/functions/efi-criar-pix/index.ts`, `homologacao/bloco1/supabase/functions/efi-criar-cobranca-link/index.ts`, `efi-cobrancas-webhook-hml-20261118/index.ts`, `supabase/functions/obrix-hml-pix-webhook-inbox-20261119/index.ts` | Removido código morto inseguro; imposto `MAX_BODY = 32768` (`413`), `TOKEN_RE`, segredo `>= 32`, suporte ao header `x-obrix-webhook-hmac` e `AbortSignal.timeout(12000)` no webhook de cobranças; webhook Pix inbox compatibilizado com `obrix<30-hex>` (R$ 39,90 / R$ 399,00) e `^E[a-zA-Z0-9]{31}$`, mantendo *fail-closed* e `assinaturas_ativadas: 0`. | Corrigido e testado |
| **A1** | Alta | Falha de criação na Efí sobrescrevia `detalhes` (apagando `serie: 'bloco1-hml-v1'`) e travava `requestId` em `409`; pagador fictício sem trava explícita de sandbox; mensagem incorreta de método. | `homologacao/bloco1/supabase/functions/efi-criar-pix/index.ts`, `homologacao/bloco1/supabase/functions/efi-criar-cobranca-link/index.ts`, `obrix-assinaturas-main.js` | Preservados `serie` e `homologacao_teste` em erros; habilitado `:retry:<id>` quando `status = 'rejeitado'` sem ID no provedor; adicionada trava proibindo pagador fictício fora de `cobrancas-h.api.efipay.com.br`; mensagem de método corrigida. | Corrigido e testado |
| **A2** | Alta | Ausência de bloqueio no backend contra múltiplas cobranças pendentes simultâneas da mesma empresa e contra emissão em plano permanente ativo. | `homologacao/bloco1/supabase/functions/efi-criar-pix/index.ts`, `homologacao/bloco1/supabase/functions/efi-criar-cobranca-link/index.ts` | Adicionada checagem por `empresa_id`: bloqueia emissão em plano `permanente` ativo (`409`), reutiliza cobrança aberta idêntica e bloqueia emissão paralela de método/plano diferente (`409`). | Corrigido e testado |
| **A3** | Alta | Reversão acoplada a `private.obrix_reverter_pagamento_assinatura_hml_ensaio`, mantinha assinatura ativa por pagamento antigo vencido e protegia permanente apenas quando `status = 'ativo'`. | `homologacao/bloco1/supabase/bloco1_hml_estado.sql`, `homologacao/bloco1/tests/liquidacao.rollback.sql` | Criada `private.obrix_hml_reverter_v1` dedicada: valida `private.obrix_hml_liquidacoes_v1`, protege `plano = 'permanente'` incondicionalmente e recalcula vigência exclusivamente com pagamentos aprovados não revertidos com `periodo_concedido_fim > now()`. | Corrigido e testado |
| **A4** | Alta | Cron varria registros históricos sem janela/limite, sem timeout nas chamadas Pix e descartando erros; SQLs não eram idempotentes. | `homologacao/bloco1/supabase/functions/obrix-hml-conciliar-bloco1/index.ts`, `homologacao/bloco1/supabase/bloco1_hml_liquidacao.sql`, `homologacao/bloco1/supabase/bloco1_hml_estado.sql`, `homologacao/bloco1/supabase/bloco1_hml_cron.sql` | Adicionada janela de 90 dias para `aprovado`/`expirado`, `MAX_PER_RUN = 200`, skip sem identificador no provedor, `AbortSignal.timeout(12000)` no Pix e log estruturado sanitizado; SQLs tornados idempotentes (`CREATE TABLE IF NOT EXISTS`, `CREATE OR REPLACE FUNCTION`, `cron.unschedule`). | Corrigido e testado |
| **A5** | Alta | Liquidação não limpava eventual cancelamento programado; Realtime não atualizava `OBRIX_ASSINATURA.load()`; painel HML ocultava boleto direto/cartão e não recarregava a assinatura. | `homologacao/bloco1/supabase/bloco1_hml_liquidacao.sql`, `obrix-realtime-sync.js`, `obrix-assinaturas-main.js` | `obrix_hml_liquidar_v1` limpa `cancelar_ao_vencimento`/`cancelamento_programado_em` se existirem no schema; `obrix-realtime-sync.js` chama `OBRIX_ASSINATURA.load()` em eventos de `assinaturas`/`pagamentos_assinatura` da própria `empresa_id`; `obrix-assinaturas-main.js` adiciona verificação do Bloco 1, lista boleto direto/cartão e recarrega `load()` quando `aplicado === true`. | Corrigido e testado |
| **M1** | Média | `efi-cobrancas-reprocessar-hml-20261118` permitia replay global da inbox por `proprietario`/`administrador` de empresas clientes. | `supabase/functions/efi-cobrancas-reprocessar-hml-20261118/index.ts` | Restrito exclusivamente a token de cron (`obrix_hml_efi_cron_autorizar`) ou admin interno (`HML_ADMIN_IDS` + `obrix_hml_admin_autorizado`), com header `x-obrix-webhook-hmac` e timeout de 12s. | Corrigido e testado |
| **M2** | Média | 4 Edge Functions do Bloco 1 não validavam `perfil.papel` e mantinham `Access-Control-Allow-Origin: '*'`. | `efi-criar-pix/index.ts`, `efi-criar-cobranca-link/index.ts`, `efi-reconciliar-pix/index.ts`, `efi-reconciliar-cobranca/index.ts` | Exigido `perfil.papel IN ('proprietario', 'administrador')` (mantendo whitelist HML) e aplicado `corsHeadersFor(req)` com origens permitidas e `Vary: Origin`. | Corrigido e testado |
| **M3** | Média | Mapeamento divergente de `unpaid` (`expirado` no webhook vs. `rejeitado` na reconciliação/SQL) e `CASE` sensível a caixa em `obrix_hml_estado_efi_v1`. | `_shared/recebimento.mjs`, `bloco1_hml_estado.sql`, `efi-reconciliar-cobranca/index.ts`, `efi-cobrancas-webhook-hml-20261118/index.ts` | Centralizado `mapProviderStatus` (`unpaid` → `rejeitado`) e aplicada normalização `lower(trim(coalesce(p_estado, '')))` no SQL. | Corrigido e testado |
| **M4** | Média | `efi-criar-pix`, `efi-reconciliar-pix` e `efi-reconciliar-cobranca` retornavam `err.message` bruto ao cliente HTTP. | `efi-criar-pix/index.ts`, `efi-reconciliar-pix/index.ts`, `efi-reconciliar-cobranca/index.ts` | Detalhes mantidos apenas em `console.error` do servidor; respostas HTTP e `detalhes.erro` sanitizados. | Corrigido e testado |
| **B1** | Baixa | `obrix-android-inicial/obrix-assinaturas-main.js` exibia plano `mensal`/`anual` como ativo mesmo com `periodo_fim` vencido ou nulo. | `obrix-android-inicial/obrix-assinaturas-main.js` | Aplicada checagem `pagamentoVigente` preservando integralmente o layout e o CSS Android. | Corrigido e testado |
| **B2** | Baixa | Testes `obrix-prepublish-safety-gate.cjs` (CRLF no Windows) e `obrix-preview-backend-isolation.cjs` (ref antigo de 16/11) quebravam localmente. | `tests/obrix-prepublish-safety-gate.cjs`, `tests/obrix-preview-backend-isolation.cjs` | Normalização `\r\n` → `\n` e atualização do ref HML + testes de isolamento de `obrix-android-inicial/`, sem desativar proteções. | Corrigido e testado |

---

## 2. Resultado Exato dos Testes Locais (Node.js `v22.23.5`, Offline / Sandbox)

### A) Suítes `node --test` (14 arquivos — 147 casos)
- **Aprovados:** **132 casos**
  - **Bloco 1 (2 arquivos — 100% aprovados):**
    - `homologacao/bloco1/tests/recebimento.test.mjs`: **33/33**
    - `homologacao/bloco1/tests/auditoria-bloco1-regressoes.test.mjs`: **20/20**
  - **Segurança, isolamento e funcionalidades (7 arquivos — 100% aprovados):**
    - `tests/obrix-preview-backend-isolation.cjs`: **10/10**
    - `tests/obrix-prepublish-safety-gate.cjs`: **14/14**
    - `tests/obrix-delete-account-cors.cjs`: **5/5**
    - `tests/obrix-delete-account-storage.cjs`: **8/8**
    - `tests/obrix-documentos-viewer.cjs`: **5/5**
    - `tests/obrix-excluir-conta-fluxo-seguro.cjs`: **20/20**
    - `tests/progress-without-flicker.cjs`: **1/1**
  - **Aprovados parciais em 5 suítes legadas fora do Bloco 1:** **16 casos**
- **Reprovados:** **15 casos** (todos pré-existentes em 5 suítes legadas fora do escopo do Bloco 1, não alteradas):
  - `tests/obrix-hml-auth-callback-publico.cjs` (0/9 — 9 falhas)
  - `tests/obrix-pagamento-rpc-frontend.cjs` (4/7 — 3 falhas)
  - `tests/obras-sem-repintura-sincronizacao.cjs` (3/4 — 1 falha)
  - `tests/obrix-canonical-domain.test.mjs` (4/5 — 1 falha)
  - `tests/obrix-sw-fast-versioned.cjs` (5/6 — 1 falha)

### B) Scripts standalone em `tests/` (7 arquivos)
- **Aprovados:** **2 arquivos** (`obrix-desktop-abertura-sem-piscadas-20261114.cjs`, `obrix-startup-duplicate-loader-audit.cjs`)
- **Reprovados:** **5 arquivos** (`obrix-change-scope.cjs`, `obrix-contraste-temas-20261113.cjs`, `obrix-correcoes-menu-pdf-historico-20261114.cjs`, `obrix-navigation-layout-20261113.cjs`, `obrix-release-guard-20261113.cjs` — guardas de baselines antigos de 13–14/11 fora do Bloco 1)

### C) Verificações sintáticas (`node --check`)
- **Aprovados:** **17/17** arquivos `.js`/`.mjs`/`.ts` modificados/criados (`0` falhas)

### D) Testes não executados localmente (26 arquivos)
- **21** testes E2E Playwright em `tests/*.cjs` (exigem `playwright@1.62.1` + Chromium/WebKit)
- **2** testes de integração Supabase JS (`tests/obrix-hml-local-integracao.cjs`, `tests/obrix-e2e-runtime-hml-branch-20261116.mjs` — exigem Docker/Supabase local ou segredo HML)
- **1** teste SQL transacional (`homologacao/bloco1/tests/liquidacao.rollback.sql` — exige `psql` + Supabase HML conectado)
- **2** validadores de lock (`.github/scripts/validate-obrix-offline-v3-lock.mjs`, `.github/scripts/validate-obrix-visual-full-lock.mjs` — exigem branch `main` local)

---

## 3. Pendências Externas Mantidas como NÃO APROVADAS

- **Autenticação 3DS:** pendente de resposta externa da Efí no chamado **Erro 3DS-13336**.
- **Captura definitiva do cartão de crédito:** pendente de validação real após resolução do 3DS.
- **Entrega automática da notificação original do boleto pela Efí:** pendente de comprovação ponta a ponta.
- **Homologação financeira controlada em produção:** não iniciada.

---

## 4. Verificação de Segurança e Alerta de Deploy Vercel

- **`git diff --check`:** aprovado (`exit 0`, sem erros de formatação/conflito).
- **Varredura de segredos e dados pessoais:** nenhuma credencial, token, certificado ou dado pessoal real encontrado. A única referência de 11 dígitos permanece sendo o pagador fictício oficial do sandbox Efí (`Gorbadoc Oldbuck` / `94271564656`) em `efi-criar-cobranca-link/index.ts`, agora travado em código exclusivamente para `cobrancas-h.api.efipay.com.br`.
- **Alerta Vercel antes de qualquer `git push`:** `vercel.json` desabilita deploy automático **apenas** para `"test/obrix-legal-20261127": false`. O envio (`push`) de `audit/obrix-bloco1-correcoes-20261128` sem adicioná-la a `git.deploymentEnabled` em `vercel.json` **pode disparar automaticamente implantações de Preview na Vercel** nos projetos conectados ao repositório GitHub `junioalef7-sys/Alef-obras`.
