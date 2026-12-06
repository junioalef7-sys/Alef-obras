# Consolidação Técnica e Validação — Blocos 1 e 2 do OBRIX (Etapas 2 e 3)

- **Data:** 05/12/2026
- **Branch de consolidação:** `hml/obrix-consolidacao-b1-b2-20261205` (sem merge automático; `main`, `test/obrix-legal-20261127` e `audit/obrix-bloco1-correcoes-20261128` preservadas intactas)
- **Pontos de restauração:** `backup/hml-bloco2-20261205` (`01e353a652957ab49a652526a26ebfe841d5f789`) e `backup/audit-bloco1-20261205` (`5b88f6d9c72a7b0097e0b410dd866901a57ed3a4`)
- **Supabase HML autorizado:** `xavwkfgrnowmusbkbiea` (OBRIX oficial `gnvclctqnwxnjxydzhwc` protegido e intocado)
- **Chamado Efí vigente:** `Retorno 3DS-13372`

---

## 1. Resumo das Correções Aplicadas (Etapa 2)

| Achado | Gravidade | Correção Efetivada | Artefatos |
| :-: | :-: | :--- | :--- |
| **C3 (B2) / C1, B1 (B1)** | Crítica / Baixa | Isolamento *fail-closed* em `obrix-admin.js`, `obrix-admin-notificacoes.js` e `obrix-android-inicial/obrix-backend-adapter.js`; injeção de `../obrix-hml-config.js` em `obrix-android-inicial/obrix.html`; exclusão de `obrix-admin*` e `fotos-recuperadas.html` em `.vercelignore`; vigência `pagamentoVigente` no Android. | `.vercelignore`, `obrix-admin.html`, `obrix-admin.js`, `obrix-admin-notificacoes.js`, `obrix-android-inicial/*` |
| **C2 (B2) / C2, C3 (B1)** | Crítica | Unificação byte-a-byte de `efi-cobrancas-webhook-hml-20261118/index.ts` e `_shared/recebimento.mjs` nas duas árvores (mantendo `confirmedRefunds` + `mapProviderStatus`), remoção de fallback legado, `MAX_BODY=32768`, `TOKEN_RE`, segredo ≥ 32, header `x-obrix-webhook-hmac`, timeout 12 s; remoção de código morto inseguro (`derivedWebhookHmac`/`x-skip-mtls-checking`); compatibilização do webhook Pix inbox com Bloco 1/2 (`assinaturas_ativadas: 0`). | `homologacao/bloco1/supabase/functions/*`, `supabase/functions/*` |
| **A1 (B2)** | Alta | `private.obrix_hml_recalcular_apos_reversao` preserva período pago contíguo ao trial vigente quando outra cobrança é revertida durante o trial, mantendo bloqueio contra antecipação de períodos futuros com lacuna, respeito a cancelamentos programados e proteção de permanentes. | `homologacao/bloco2/supabase/20261205120000_auditoria_bloco2_consolidacao.sql` |
| **A2 (B2)** | Alta | Criada `obrix_admin_hml.concluir_solicitacoes_cartao()` + agendamento idempotente `pg_cron` (`obrix-hml-concluir-solicitacoes-cartao`) para concluir solicitações de cartão e gravar histórico após `refunded` confirmado pela Efí; estados `refunded`/`contested` diferenciados em `estorno.mjs` e na UI. | `20261205120000_auditoria_bloco2_consolidacao.sql`, `obrix-hml-reembolso-cartao/*`, `obrix-assinaturas-main.js` |
| **A3 (B2)** | Alta | Adicionada coluna `envio_operador_id` e removido filtro restritivo `operador_id = p_operador` em `public.obrix_hml_reservar_envio_cartao`, eliminando falso bloqueio `409` entre operadores autorizados distintos. | `20261205120000_auditoria_bloco2_consolidacao.sql` |
| **A4 (B2)** | Alta | Preservada automação estrita 1:1 em `obrix_admin_hml.concluir_solicitacoes_pix()` e criada `public.obrix_hml_pix_conciliar_multiplas(uuid, text)` para conclusão administrativa assistida com justificativa quando devolução integral Pix soma múltiplas parciais confirmadas pela Efí. | `20261205120000_auditoria_bloco2_consolidacao.sql`, `obrix-assinaturas-main.js` |
| **A5 (B2) / M1 (B1)** | Alta | `efi-cobrancas-reprocessar-hml-20261118` restrito exclusivamente a token de cron (`obrix_hml_efi_cron_autorizar`) ou admin interno (`HML_ADMIN_IDS` + `obrix_hml_admin_autorizado`), com header HMAC e timeout 12 s. | `supabase/functions/efi-cobrancas-reprocessar-hml-20261118/index.ts` |
| **A6 (B2) / A1, A2 (B1)** | Alta | Bloqueio contra emissão em plano `permanente` ativo e contra cobranças abertas concorrentes por empresa; `:retry:<id>` para falhas sem ID externo; preservação de `detalhes.serie` em erros; trava explícita de sandbox para pagador fictício. | `efi-criar-pix/index.ts`, `efi-criar-cobranca-link/index.ts` |
| **M1 (B2) / A4 (B1)** | Média | `MAX_PER_RUN = 200`, janela de 90 dias (incluindo `rejeitado`), skip sem identificador, timeouts 12 s no Pix/Cobranças e logs sanitizados em `obrix-hml-conciliar-bloco1`; scripts SQL tornados idempotentes. | `obrix-hml-conciliar-bloco1/index.ts`, `bloco1_hml_*.sql` |
| **M2 (B2)** | Média | Criada `private.obrix_hml_eh_simulado(jsonb)` padronizando a checagem de pagamento simulado em todas as funções SQL dos Blocos 1 e 2. | `20261205120000_auditoria_bloco2_consolidacao.sql` |
| **M3 (B2)** | Média | Criada tabela privada `obrix_admin_hml.pendencias_conciliacao` preenchida de forma deduplicada por `encerrar_cancelamentos_vencidos()` quando há pagamento legado sem `periodo_concedido_fim`. | `20261205120000_auditoria_bloco2_consolidacao.sql` |
| **M4 (B2) / M2, M4 (B1)** | Média | CORS por origem permitida (`corsHeadersFor`), validação de `perfil.papel` e sanitização de erros HTTP nas 4 Edge Functions do Bloco 1. | `efi-criar-*`, `efi-reconciliar-*` |
| **M5, B2, B3 (B2) / A5 (B1)** | Média / Baixa | Removido bloqueio permanente de `edicao('assinatura')` após `focusout`; `obrix-realtime-sync.js` recarrega `OBRIX_ASSINATURA` em eventos de `assinaturas`/`pagamentos_assinatura`/`obrix_solicitacoes_assinatura`; seletor de cobranças inclui boleto direto e cartão; botão `Verificar pagamento no sandbox`; pré-validação de referência bancária de boleto na UI. | `obrix-sync-geral-leve-20261108.js`, `obrix-realtime-sync.js`, `obrix-assinaturas-main.js`, `obrix-pos-login-loader.js`, `obrix.html` |
| **B4, B5 (B2) / B2 (B1)** | Baixa | Normalização CRLF em `obrix-prepublish-safety-gate.cjs`, atualização e ampliação de `obrix-preview-backend-isolation.cjs`, UUID estrito em `obrix-hml-reembolso-cartao/index.ts`. | `tests/obrix-prepublish-safety-gate.cjs`, `tests/obrix-preview-backend-isolation.cjs`, `obrix-hml-reembolso-cartao/index.ts` |

---

## 2. Resultados dos Testes Executados Localmente (Etapa 3)

| Suíte | Executado | Resultado |
| :--- | :---: | :---: |
| `homologacao/bloco1/tests/recebimento.test.mjs` | Sim | **33 pass / 0 fail** |
| `homologacao/bloco1/tests/devolucoes.test.mjs` | Sim | **10 pass / 0 fail** |
| `homologacao/bloco2/tests/cartao.mjs` | Sim | **9/9 asserções (exit 0)** |
| `homologacao/bloco2/tests/sync-pedidos.cjs` | Sim | **2 pass / 0 fail** |
| `homologacao/bloco2/tests/auditoria-bloco1-e-bloco2-regressoes.test.mjs` | Sim | **13 pass / 0 fail** |
| `tests/obrix-preview-backend-isolation.cjs` | Sim | **10 pass / 0 fail** |
| `tests/obrix-prepublish-safety-gate.cjs` | Sim | **14 pass / 0 fail** |
| `tests/obrix-delete-account-cors.cjs` + `storage` + `excluir-conta-fluxo-seguro` | Sim | **33 pass / 0 fail** |
| `node --check` (11 arquivos `.js`/`.mjs` modificados) | Sim | **11/11 OK** |
| **Total local executado** | **Sim** | **124/124 aprovados (0 falhas)** |

---

## 3. Itens Remotos Pendentes de Autenticação HML (NÃO Executados / NÃO Aprovados)

Como o Supabase CLI (`LegacyPlatformAuthRequiredError`) e a Vercel CLI (`Logged out`) estão desconectados no ambiente local, permanecem **pendentes para retomada imediata após autenticação exclusiva em HML (`xavwkfgrnowmusbkbiea` / Preview `obrix-restauracao-app-isolado-20261118`)**:

1. Versionamento dos objetos exclusivos do banco/functions remotas (`obrix-hml-devolucao-pix`, `obrix-hml-diagnostico-devolucao`, `obrix-hml-executar-devolucao-mensal`, DDL/RLS base de `obrix_solicitacoes_assinatura` e `obrix_admin_hml.*`) usando `homologacao/bloco2/scripts/exportar-objetos-remotos-hml.ps1`.
2. Aplicação da migração `homologacao/bloco2/supabase/20261205120000_auditoria_bloco2_consolidacao.sql` e deploy das Edge Functions atualizadas exclusivamente em `xavwkfgrnowmusbkbiea`.
3. Execução transacional (`ROLLBACK`) das fixtures SQL contra `xavwkfgrnowmusbkbiea`:
   - `homologacao/bloco2/tests/consolidacao_auditoria.rollback.sql` (nova — cobre A1, A2, A3, A4, M2, M3)
   - `homologacao/bloco2/tests/boleto_conciliacao.rollback.sql`
   - `homologacao/bloco2/tests/cancelamentos_e_reservas.rollback.sql`
   - `homologacao/bloco2/tests/cliente_admin.rollback.sql`
   - `homologacao/bloco2/tests/pix.rollback.sql`
   - `homologacao/bloco2/tests/pix_solicitacao.rollback.sql`
   - `homologacao/bloco1/tests/liquidacao.rollback.sql` e `homologacao/bloco1/release-financeiro/*.rollback.sql`
   - Ensaio de concorrência real com duas sessões paralelas no banco HML.
4. Conferência de correspondência entre GitHub, Supabase (`xavwkfgrnowmusbkbiea`) e Vercel Preview (`obrix-restauracao-app-isolado-20261118`), e consolidação final da branch única de homologação após aprovação remota.

---

## 4. Sete Pendências de Comprovação Financeira Externa Preservadas (NÃO Aprovadas)

- **Bloco 1:**
  1. Autenticação 3DS — chamado vigente na Efí: **Retorno 3DS-13372** (aberto em 05/12/2026; referência anterior: `Erro 3DS-13336`).
  2. Captura definitiva do cartão de crédito.
  3. Entrega automática da notificação original do boleto pela Efí.
  4. Homologação financeira controlada em produção (condicionada a autorização futura).
- **Bloco 2:**
  5. Ciclo completo de devolução Pix para pagamento de plano elegível confirmado pela Efí.
  6. Comprovante bancário e conciliação de boleto com extrato real.
  7. Estorno efetivo de cartão de crédito após cobrança paga/capturada.
