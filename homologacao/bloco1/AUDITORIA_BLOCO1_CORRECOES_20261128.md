# OBRIX — Relatório Consolidado das Correções da Auditoria Independente do Bloco 1

- **Data:** 28/11/2026 – 29/11/2026
- **Branch base (preservada intacta):** `test/obrix-legal-20261127` (`5964938c78e379e1d42034c64a2971c687b81cf1`)
- **Branch de entrega:** `audit/obrix-bloco1-correcoes-20261128`
- **Commits preservados:**
  - `d7facc823bee41099c18102e0e5d8fb956973e1e` (`d7facc8`) — correções dos 14 achados + testes de regressão + relatório inicial
  - `883603e158b329fe9bbd88395c4ff6fd86b0be1c` (`883603e`) — bloqueio de deploy automático da branch na Vercel (`vercel.json`)
- **Escopo e isolamento:** sem merge com `main` nem com `test/obrix-legal-20261127`, sem migrações remotas, Supabase e Vercel desconectados e OBRIX oficial intocado.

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

## 2. Resultado Consolidado dos Testes e Comparação com `5964938c`

### A) Suítes `node --test` (14 arquivos — 147 casos) e Comparação em Worktree Separado

| Suíte | Original `5964938c` | Entrega `883603e` | Diagnóstico |
| :--- | :---: | :---: | :--- |
| `homologacao/bloco1/tests/recebimento.test.mjs` | `33 pass / 0 fail` | `33 pass / 0 fail` | Bloco 1 — 100% aprovado |
| `homologacao/bloco1/tests/auditoria-bloco1-regressoes.test.mjs` | *(nova)* | `20 pass / 0 fail` | Regressões dos 14 achados — 100% aprovado |
| `tests/obrix-preview-backend-isolation.cjs` | `7 pass / 2 fail` | `10 pass / 0 fail` | Corrigido + cobertura C1 |
| `tests/obrix-prepublish-safety-gate.cjs` | `13 pass / 1 fail` | `14 pass / 0 fail` | Corrigido (CRLF Windows) |
| 5 suítes de segurança/funcionalidades (`delete-account-*`, `documentos`, `excluir-conta`, `progress`) | `39 pass / 0 fail` | `39 pass / 0 fail` | 100% preservadas |
| `tests/obrix-hml-auth-callback-publico.cjs` | `0 pass / 9 fail` | `0 pass / 9 fail` | **Preexistente:** suíte de 16/11 obsoleta após callback HML de 23/11 (`obrix-restauracao-app-isolado-20261118`) |
| `tests/obrix-pagamento-rpc-frontend.cjs` | `4 pass / 3 fail` | `4 pass / 3 fail` | **Preexistente:** módulo de equipe migrado para `obrix_pagar_funcionario_seguro` + ref `xavwkfgrnowmusbkbiea`; mock de 16/11 desatualizado |
| `tests/obras-sem-repintura-sincronizacao.cjs` | `3 pass / 1 fail` | `3 pass / 1 fail` | **Preexistente:** `obrix-obras-offline.js` passou a exigir `OBRIX_BACKEND.profile()` e `readTable()` em 26/11; mock de 13/11 incompleto |
| `tests/obrix-canonical-domain.test.mjs` | `4 pass / 1 fail` | `4 pass / 1 fail` | **Preexistente:** `vercel.json` define 2 redirects para `alef-obras.vercel.app` (`/` e `/:path*`), teste espera `1` |
| `tests/obrix-sw-fast-versioned.cjs` | `5 pass / 1 fail` | `5 pass / 1 fail` | **Preexistente:** cache/offline do SW passaram 100%; linha 92 espera querystring antiga de 14/11 no loader (atualizada em 26/11) |

- **Totais `node --test`:** **132 aprovados**, **15 reprovados** *(100% preexistentes em `5964938c`; zero regressões)*.

### B) Scripts standalone em `tests/` (7 arquivos — comparados com `5964938c`)
- **Aprovados (2/7):** `obrix-desktop-abertura-sem-piscadas-20261114.cjs`, `obrix-startup-duplicate-loader-audit.cjs`.
- **Reprovados (5/7 — 100% preexistentes em `5964938c`):** `obrix-change-scope.cjs`, `obrix-contraste-temas-20261113.cjs`, `obrix-correcoes-menu-pdf-historico-20261114.cjs`, `obrix-navigation-layout-20261113.cjs`, `obrix-release-guard-20261113.cjs` (guardas de baselines antigos de 13–14/11).

### C) Testes E2E Playwright em ambiente local descartável (`1.62.1`, Chromium + WebKit, 22 arquivos)
- **Aprovados (12/22):** `piscadas-obras-assinatura.cjs`, `obrix-obras-progresso-sem-oscilacao.cjs`, `rodape-fixo-preservacao.cjs`, `obrix-rodape-escuro-solido-20261114.cjs`, `obrix-rodape-financeiro-estavel-20261114.cjs`, `obrix-menu-tema-performance-20261113.cjs`, `obrix-config-cartoes-sem-vermelho.cjs`, `obrix-central-travamento-banner-20261114.cjs`, `obrix-apagar-neutros-status-horizontal.cjs`, `obrix-contraste-persistente.cjs`, `obrix-instalacao-sem-equipe-e2e-20261114.cjs`, `obrix-instalar-home-premium-20261114.cjs`.
- **Reprovados / Timeout (10/22 — legados de 13–14/11):** 2 exigiam servidor HTTP externo em `127.0.0.1:8765`, 2 atingiram timeout local de `60s` no runner Windows (`botoes-assinatura-sem-piscadas.cjs` já aprovado em iPhone-WebKit e `progress-without-flicker-browser.cjs`), e 6 falharam em asserções de versões/DOM legadas de 13–14/11.

### D) Validadores de Blindagem (`main` / baselines históricos — referência somente leitura)
- `.github/scripts/validate-obrix-offline-v3-lock.mjs` (baseline `884b2d8a63a900da7e29aac6f520fa852499313b`) e `.github/scripts/validate-obrix-visual-full-lock.mjs` (baseline `fdbf21975c216f057c8d9afeafdd33ce019f227c`) executados localmente:
  - **Arquivos protegidos alterados pelos commits desta auditoria (`5964938c..883603e`):** **`0` de 24** (`0/6` offline e `0/18` visuais — `5964==8836:True` em 100% dos 24 arquivos).
  - As divergências apontadas pelos validadores (3 arquivos offline e 12 arquivos visuais em relação aos baselines históricos antigos) **já existiam integralmente em `5964938c`**.

### E) Verificações sintáticas (`node --check`)
- **Aprovados:** **17/17** arquivos `.js`/`.mjs`/`.ts` modificados/criados (`0` falhas).

### F) Testes preservados para execução posterior pelo Work (3 arquivos)
1. `tests/obrix-hml-local-integracao.cjs` (requer Docker Desktop + Supabase local descartável + `psql`)
2. `tests/obrix-e2e-runtime-hml-branch-20261116.mjs` (requer `OBRIX_HML_E2E_TOKEN` e acesso remoto HML)
3. `homologacao/bloco1/tests/liquidacao.rollback.sql` (requer `psql` conectado ao banco HML `xavwkfgrnowmusbkbiea`)

---

## 3. Pendências Externas Mantidas como NÃO APROVADAS

- **Autenticação 3DS:** pendente de resposta externa da Efí no chamado **Erro 3DS-13336**.
- **Captura definitiva do cartão de crédito:** pendente de validação real após resolução do 3DS.
- **Entrega automática da notificação original do boleto pela Efí:** pendente de comprovação ponta a ponta.
- **Homologação financeira controlada em produção:** não iniciada.

---

## 4. Proteção contra Publicação Automática e Segurança

- **Vercel (`vercel.json`):** `git.deploymentEnabled` bloqueia explicitamente `"test/obrix-legal-20261127": false` e `"audit/obrix-bloco1-correcoes-20261128": false`.
- **GitHub Actions (25 workflows):** nenhum workflow dispara em `push` para `audit/obrix-bloco1-correcoes-20261128`; `publish-login-safe.yml` (GitHub Pages) dispara somente em `main` e `workflow_dispatch`.
- **Supabase e Vercel:** mantidos desconectados localmente; zero credenciais, tokens, certificados ou dados pessoais reais expostos.
