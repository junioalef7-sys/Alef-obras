# Consolidação Técnica — Blocos 1 e 2 do OBRIX (Etapa 1)

- **Data:** 05/12/2026
- **Branch de consolidação controlada (sem merge automático):** `hml/obrix-consolidacao-b1-b2-20261205`
- **Base de partida:** `origin/test/obrix-legal-20261127` (`01e353a652957ab49a652526a26ebfe841d5f789`)
- **Branch de auditoria do Bloco 1 comparada:** `audit/obrix-bloco1-correcoes-20261128` (`5b88f6d9c72a7b0097e0b410dd866901a57ed3a4`)
- **Supabase HML autorizado:** `xavwkfgrnowmusbkbiea` (oficial `gnvclctqnwxnjxydzhwc` protegido e intocado)
- **Chamado Efí vigente:** `Retorno 3DS-13372`

---

## 1. Pontos de Restauração Criados

| Referência Git | Commit | Papel |
| :--- | :---: | :--- |
| `backup/hml-bloco2-20261205` | `01e353a652957ab49a652526a26ebfe841d5f789` | Estado integral de `origin/test/obrix-legal-20261127` antes da consolidação |
| `backup/audit-bloco1-20261205` | `5b88f6d9c72a7b0097e0b410dd866901a57ed3a4` | Estado integral de `audit/obrix-bloco1-correcoes-20261128` antes da consolidação |

As branches originais `test/obrix-legal-20261127`, `audit/obrix-bloco1-correcoes-20261128` e `main` permanecem preservadas sem merge automático.

---

## 2. Comparação Individual das 14 Correções Originais do Bloco 1 contra `01e353a`

| ID | Gravidade | Correção Original (`d7facc8` / `audit/obrix-bloco1-correcoes-20261128`) | Status em `01e353a` (`test/obrix-legal-20261127`) | Análise e Ação na Etapa 2 |
| :-: | :-: | :--- | :---: | :--- |
| **C1** | Crítica | `.vercelignore` excluir `obrix-android-inicial/`; guarda *fail-closed* em `obrix-android-inicial/obrix-backend-adapter.js`; injeção de `../obrix-hml-config.js` em `obrix-android-inicial/obrix.html`. | **Parcialmente incorporada** | Apenas `.vercelignore` já continha `obrix-android-inicial/`. O adaptador e o HTML Android continuavam sem guarda *fail-closed*. Além disso, a auditoria do Bloco 2 encontrou `obrix-admin.html`, `obrix-admin.js`, `obrix-admin-notificacoes.js` e `fotos-recuperadas.html` apontando para produção na raiz. **Ação:** aplicar guarda *fail-closed* em todos e excluir da Preview via `.vercelignore`. |
| **C2** | Crítica | Unificar `supabase/functions/efi-cobrancas-webhook-hml-20261118/index.ts` e `_shared/recebimento.mjs` com `homologacao/bloco1/...`, removendo fallback legado. | **Ausente** | `supabase/functions/efi-cobrancas-webhook-hml-20261118/index.ts` permanece na versão legada sem `syncCharge`, e `supabase/functions/_shared/recebimento.mjs` não existe. **Ação:** unificar preservando `confirmedRefunds` e `obrix_hml_registrar_devolucoes_pix` do `01e353a` + `mapProviderStatus` e *fail-closed* de `d7facc8`. |
| **C3** | Crítica | Remover derivação de HMAC via `SERVICE_ROLE_KEY` e `x-skip-mtls-checking`; endurecer webhook de cobranças (`MAX_BODY`, `TOKEN_RE`, segredo ≥ 32, header HMAC, timeout); compatibilizar `obrix-hml-pix-webhook-inbox-20261119` com Bloco 1. | **Ausente** | Todos os pontos seguem pendentes em `01e353a`. **Ação:** incorporar integralmente na Etapa 2. |
| **A1** | Alta | Preservar `detalhes.serie` em erros de emissão, habilitar `:retry:<id>` sem ID externo, blindar pagador fictício ao sandbox e corrigir mensagem de método. | **Ausente** | Ausente em `efi-criar-pix` e `efi-criar-cobranca-link` de `01e353a`. **Ação:** incorporar integralmente na Etapa 2. |
| **A2** | Alta | Bloquear cobranças pendentes concorrentes da mesma empresa e bloquear emissão em plano `permanente` ativo. | **Ausente** | Ausente em `efi-criar-pix` e `efi-criar-cobranca-link` de `01e353a`. **Ação:** incorporar integralmente na Etapa 2. |
| **A3** | Alta | Reversão dedicada independente de `obrix_reverter_pagamento_assinatura_hml_ensaio`, protegendo `permanente` e filtrando períodos vigentes. | **Substituída por evolução superior em `01e353a` (com 1 bug residual)** | `01e353a` implementou `private.obrix_hml_recalcular_apos_reversao` (`20261129055139` e `20261129060530`), que já protege `permanente`, respeita `cancelamentos_programados` e limita `trial_fim`. Porém possui falha **A1 do Bloco 2** (perde período pago contíguo ao trial vigente quando outra cobrança é revertida durante o trial). **Ação:** preservar `obrix_hml_recalcular_apos_reversao` (não retroceder!) e corrigir A1 do Bloco 2 em nova migração. |
| **A4** | Alta | Janela de 90 dias, `MAX_PER_RUN = 200`, skip sem referência, timeouts Pix e logs sanitizados no cron `obrix-hml-conciliar-bloco1`; SQLs idempotentes. | **Ausente** | `obrix-hml-conciliar-bloco1/index.ts` e `bloco1_hml_cron.sql` em `01e353a` ainda varrem sem janela/limite/timeout. **Ação:** incorporar mantendo `syncPix` com suporte a devoluções e incluindo `rejeitado` na janela de 90 dias; tornar SQLs idempotentes. |
| **A5** | Alta | Limpeza de cancelamento programado na liquidação, Realtime de `assinaturas`/`pagamentos_assinatura` e melhorias no painel HML (`Verificar pagamento no sandbox`, listagem de boleto direto/cartão). | **Parcialmente incorporada** | `01e353a` adicionou `assinaturas` e `obrix_solicitacoes_assinatura` em `obrix-sync-geral-leve-20261108.js` e respeita `cancelamentos_programados` por timestamp. Porém `obrix-realtime-sync.js`, a limpeza defensiva de colunas legadas em `obrix_hml_liquidar_v1` e a consulta de boletos diretos/cartão no painel de `obrix-assinaturas-main.js` ficaram ausentes. **Ação:** consolidar preservando todas as telas e fluxos do Bloco 2. |
| **M1** | Média | Restringir `efi-cobrancas-reprocessar-hml-20261118` a token de cron ou admin interno (remover autorização por `perfis` de cliente). | **Ausente** | `01e353a` ainda libera replay global para qualquer `proprietario`/`administrador` de cliente. **Ação:** incorporar integralmente na Etapa 2. |
| **M2** | Média | Validar `perfil.papel` e substituir `Access-Control-Allow-Origin: '*'` por `corsHeadersFor(req)` nas 4 Edge Functions do Bloco 1. | **Ausente** | Todas as 4 funções ainda têm `CORS: '*'` e não checam `perfil.papel`. **Ação:** incorporar integralmente na Etapa 2. |
| **M3** | Média | Normalizar case no SQL (`lower(trim(...))`) e centralizar `mapProviderStatus` (`unpaid` → `rejeitado`). | **Parcialmente incorporada** | O SQL `20261129060530` já possui `lower(trim(p_estado))` e mapeia `unpaid` → `rejeitado`, mas `efi-cobrancas-webhook-hml-20261118` e `efi-reconciliar-cobranca` ainda usavam `mapStatus` local divergente. **Ação:** centralizar `mapProviderStatus` em `_shared/recebimento.mjs`. |
| **M4** | Média | Sanitizar `err.message` nas respostas HTTP de `efi-criar-pix`, `efi-reconciliar-pix` e `efi-reconciliar-cobranca`. | **Ausente** | As 3 funções ainda devolvem `err.message` bruto ao cliente HTTP. **Ação:** incorporar integralmente na Etapa 2. |
| **B1** | Baixa | Checagem `pagamentoVigente` em `obrix-android-inicial/obrix-assinaturas-main.js`. | **Ausente** | Ausente em `01e353a`. **Ação:** incorporar integralmente sem alterar layout/CSS. |
| **B2** | Baixa | Normalização CRLF em `tests/obrix-prepublish-safety-gate.cjs` e atualização de asserções em `tests/obrix-preview-backend-isolation.cjs`. | **Ausente** | Ambos os testes falham localmente em `01e353a`. **Ação:** incorporar e ampliar cobertura para `obrix-admin*`. |

---

## 3. Inventário de Objetos Remotos do Supabase HML (`xavwkfgrnowmusbkbiea`) Pendentes de Versionamento

Durante a Etapa 1, verificou-se que o Supabase CLI e a Vercel CLI locais encontram-se **desconectados** (`LegacyPlatformAuthRequiredError` / `Logged out`), razão pela qual os objetos exclusivos do ambiente remoto `xavwkfgrnowmusbkbiea` abaixo **não puderam ser baixados nesta execução local** e permanecem inventariados para extração imediata assim que a sessão HML for autenticada:

1. **Tabelas, índices e políticas RLS base:**
   - `public.obrix_solicitacoes_assinatura`
   - `obrix_admin_hml.operadores`
   - `obrix_admin_hml.decisoes`
   - `obrix_admin_hml.cancelamentos_programados`
   - `obrix_admin_hml.devolucoes_pix`
2. **Funções SQL / RPCs base:**
   - `obrix_admin_hml.autorizado()` e `public.obrix_hml_admin_autorizado()`
   - `obrix_admin_hml.listar()`
   - `public.obrix_hml_admin_decidir(uuid, text, text)`
   - `public.obrix_hml_admin_historico(uuid)`
   - `public.obrix_hml_programar_cancelamento(uuid, text)`
   - `public.obrix_hml_preparar_devolucao_pix(uuid)`
3. **Edge Functions de devolução Pix:**
   - `obrix-hml-devolucao-pix`
   - `obrix-hml-diagnostico-devolucao`
   - `obrix-hml-executar-devolucao-mensal`

> **Observação:** o arquivo `homologacao/bloco2/supabase/20261205120000_auditoria_bloco2_consolidacao.sql` (criado na Etapa 2) versiona integralmente todas as correções SQL incrementais de consolidação e o script auxiliar `homologacao/bloco2/scripts/exportar-objetos-remotos-hml.ps1` documenta a extração somente leitura das definições acima exclusivamente de `xavwkfgrnowmusbkbiea`.
