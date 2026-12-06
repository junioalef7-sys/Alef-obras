# OBRIX · Verificação de N1 a N5 em 06/12/2026

## Origem e limites

A auditoria conclusiva de 05/12/2026 foi aplicada à base Git [41e9047a](https://github.com/junioalef7-sys/Alef-obras/commit/41e9047aba6a3204c50961158bebf95020396eee) da branch `test/obrix-legal-20261127`. SHA-256 do relatório recebido: `9c629db8732762d71b2987140a8d0d28a1e47449b3bcd3d9a444eebec78396fc`.

O ponto anterior da Vercel é [dpl_9THXweGqAHE2DkGLrbmW2SpuCbAB](https://vercel.com/obrix3/obrix-restauracao-app-isolado-20261118/9THXweGqAHE2DkGLrbmW2SpuCbAB). O projeto usado foi `obrix-restauracao-app-isolado-20261118`. A versão de teste desta entrega é identificada pelo SHA do commit que contém este relatório e pelo status Vercel associado ao mesmo SHA.

Antes das mudanças foram salvas as fontes instaladas, versões, modos de autenticação, DDLs, ACLs e políticas de `xavwkfgrnowmusbkbiea`. O histórico de referência do banco termina em `20261205203719`. As cópias completas com identificadores internos ficam fora da árvore pública. A base contém as duas políticas anteriores na migração de 27/11 e o finalizador anterior em `20261205203719`. A nova migração usa pré-condições para evitar substituir uma definição divergente. As versões originais dos quatro utilitários de 20/11, que só existiam no Supabase, diferem das novas apenas pela adição de bloqueio de redirecionamento nas requisições.

## Evidências por achado

| Achado | Resultado interno | Evidência |
| --- | --- | --- |
| N1 | Aprovado | Catalogadas 40 rotinas e 21 tabelas com DDL, ACLs, colunas, dependências, índices, restrições, gatilhos e políticas. Conferência por leitura do catálogo instalado e restauração transacional em três esquemas descartáveis. A restauração produziu as 40 rotinas e as 21 tabelas com RLS. A transação foi revertida e a consulta final mostrou zero objetos de ensaio. |
| N2 | Aprovado | Os dois webhooks interromperam a leitura no byte 32.769 em testes locais sem Content-Length. O leitor foi cancelado e liberado, com HTTP 413. O limite exato de 32 KiB seguiu para autenticação ou validação. O contrato de rede requer timeout e rejeição de redirecionamentos. SHA-256 das duas cópias do webhook de cobranças: `31e215e95500fa55469e442b2eb6050e0f467ba5d9c190ae23dfb70e62489689`. |
| N3 | Aprovado | Testes dos handlers de seis funções com origens de homologação e localhost, origens desconhecidas, sufixo falso e origem nula. Rejeição 403, preflight autorizado 204 e Vary em Origin. POST de navegador autorizado sem sessão obteve 401. Requisições de serviço sem Origin ainda exigem Bearer e as verificações internas de usuário e operador. Os dois utilitários de R$ 1,00 seguem inventariados para retirada ao encerrar o ensaio. |
| N4 | Aprovado | Antes da correção, o teste levantou a exceção “Cancelamento aceito em estado cancelado”. Após a correção, os estados cancelado, vencido e inadimplente e o plano permanente foram bloqueados. Mensal e anual ativos e reembolso elegível após cancelamento foram aceitos. O segundo proprietário da empresa leu o pedido. Funcionário e proprietário de outra empresa tiveram leitura e inserção bloqueadas. A política própria de leitura do operador foi preservada. |
| N5 | Aprovado | A suíte ampliada verifica as três migrações de 05/12, a migração nova, o limite de 200 registros do conciliador mesmo com todos os identificadores ausentes, emissão com HTTP 400/422 e manutenção em processamento nas falhas 500, 503 e timeout. A fixture ampliada rejeita uma devolução única pelo caminho de múltiplas parciais e verifica os tipos JSON da marca de simulação no próprio finalizador. |

O finalizador antigo falhava sob `service_role` com SQLSTATE `42501` ao resolver o esquema privado. A correção usa uma função SQL de corpo pré-resolvido, com privilégios do chamador, e restringe a leitura do cancelamento a três colunas. O esquema privado segue sem USAGE para esse papel. O teste demonstrou preservação do plano permanente em status cancelado, limite de acesso pelo cancelamento agendado, idempotência e uma única decisão. O teste de planejamento cobriu o período contíguo ao trial e o período futuro separado por lacuna.

## Banco e reprodutibilidade

A migração [20261206084708](supabase/20261206084708_obrix_hml_ressalvas_financeiras_n1_n4.sql) coincide com o MD5 dos bytes de `statements[1]` no registro instalado, `825514c6aa747d73f9854a27476a16c5`. A proteção adicional de quatro tabelas internas abrange comprovantes, pendências de conciliação, reservas de reembolso e devoluções Pix. A lista de alertas de segurança do Supabase manteve os mesmos identificadores anteriores. A revisão preservou as permissões administrativas da conciliação Pix.

O [catálogo](supabase/arquivo-hml/catalogo-20261205.json) e a [referência DDL](supabase/arquivo-hml/definicoes-financeiras-hml.sql) registram o estado da migração acima. O arquivo de definições possui guarda para destino vazio. A restauração exige os componentes da plataforma Supabase, incluindo Auth e Vault. A autorização de cron consulta a visão do Vault. O provisionamento do segredo é privado. As referências do fluxo de exclusão de conta pertencem ao módulo separado já versionado em `database/obrix_hml_journal_exclusao_retomavel_20261116.sql`.

No Node 24.22.3, passaram 135 testes nomeados, sem falhas ou itens pulados, e nove verificações do adaptador de cartão. O total inclui as 124 verificações anteriores e 20 novas em [ressalvas-finais.mjs](tests/ressalvas-finais.mjs). Os testes de handlers usam os pontos de entrada reais com banco e rede em memória. Nenhuma chamada de teste saiu para o banco Efí.

```bash
node --test homologacao/bloco1/tests/{recebimento,devolucoes}.test.mjs homologacao/bloco2/tests/{sync-pedidos.cjs,auditoria-bloco1-e-bloco2-regressoes.test.mjs} tests/{obrix-delete-account-cors.cjs,obrix-delete-account-storage.cjs,obrix-excluir-conta-fluxo-seguro.cjs,obrix-preview-backend-isolation.cjs,obrix-prepublish-safety-gate.cjs}
node homologacao/bloco2/tests/cartao.mjs
```

As 14 fixtures abaixo foram executadas isoladamente com ROLLBACK no Supabase de homologação. As duas novas são `auxiliares_financeiros` e `rls_solicitacoes`. A fixture `consolidacao_auditoria` preserva os cenários anteriores.

- [cancelamento.rollback.sql](../bloco1/release-financeiro/cancelamento.rollback.sql)
- [periodos.rollback.sql](../bloco1/release-financeiro/periodos.rollback.sql)
- [reembolso-terminal.rollback.sql](../bloco1/release-financeiro/regressoes-finais/reembolso-terminal.rollback.sql)
- [trial-limitado.rollback.sql](../bloco1/release-financeiro/regressoes-finais/trial-limitado.rollback.sql)
- [liquidacao.rollback.sql](../bloco1/tests/liquidacao.rollback.sql)
- [auxiliares_financeiros.rollback.sql](tests/auxiliares_financeiros.rollback.sql)
- [boleto_conciliacao.rollback.sql](tests/boleto_conciliacao.rollback.sql)
- [cancelamentos_e_reservas.rollback.sql](tests/cancelamentos_e_reservas.rollback.sql)
- [cliente_admin.rollback.sql](tests/cliente_admin.rollback.sql)
- [consolidacao_auditoria.rollback.sql](tests/consolidacao_auditoria.rollback.sql)
- [inbox_pix_planos.rollback.sql](tests/inbox_pix_planos.rollback.sql)
- [pix.rollback.sql](tests/pix.rollback.sql)
- [pix_solicitacao.rollback.sql](tests/pix_solicitacao.rollback.sql)
- [rls_solicitacoes.rollback.sql](tests/rls_solicitacoes.rollback.sql)

Antes e depois foram contados 9 pagamentos Efí, zero aplicados, zero liquidações, 2 solicitações, 4 decisões, 7 empresas e 6 assinaturas. O cadastro de usuários mantém a mesma contagem. As publicações Realtime de assinaturas e solicitações conferiram. A observação nos três dispositivos pertence à rodada anterior. Nesta entrega, a verificação de sincronização foi automatizada.

## Edge Functions

Os 14 pacotes foram comparados com a fonte ativa antes da implantação. Cada pacote foi relido e conferido após a implantação, incluindo dependências e modo de autenticação do gateway. A inclusão de quatro utilitários de 20/11, do conciliador e das ferramentas de diagnóstico corrige chamadas e políticas adicionais encontradas ao revisar N2 e N3. Os imports compartilhados são locais ao pacote publicado. A referência privada do ensaio mensal é restaurada somente no pacote de homologação.

| Função | Versão | JWT no gateway | Chamadas fetch no código |
| --- | --- | --- | ---: |
| `efi-cobrancas-webhook-hml-20261118` | 27 → 28 | Autenticação interna | 3 |
| `obrix-hml-pix-webhook-inbox-20261119` | 3 → 4 | Autenticação interna | 0 |
| `efi-cobrancas-reprocessar-hml-20261118` | 23 → 24 | Sim | 1 |
| `obrix-hml-executar-devolucao-mensal` | 3 → 4 | Sim | 3 |
| `obrix-hml-devolucao-pix` | 2 → 3 | Sim | 2 |
| `obrix-efi-oauth-probe-hml-20261118` | 12 → 13 | Sim | 2 |
| `obrix-efi-pix-simulacao-hml-20261119` | 5 → 6 | Sim | 2 |
| `obrix-hml-diagnostico-devolucao` | 4 → 5 | Sim | 3 |
| `obrix-efi-preflight-hml-20261118` | 26 → 27 | Sim | 0 |
| `obrix-hml-efi-consulta-cartao-readonly-20261120` | 2 → 3 | Autenticação interna | 2 |
| `obrix-hml-efi-conciliar-pendentes-20261120` | 2 → 3 | Autenticação interna | 2 |
| `obrix-hml-conciliar-bloco1` | 4 → 5 | Autenticação interna | 4 |
| `obrix-hml-efi-cartao-cobranca-unica-20261120` | 2 → 3 | Autenticação interna | 3 |
| `obrix-hml-efi-link-unico-20261120` | 4 → 5 | Autenticação interna | 3 |

## Sete pendências externas sem aprovação

1. Autenticação 3DS, chamado Efí **Retorno 3DS-13372** de 05/12/2026.
2. Captura definitiva da cobrança de cartão 45123241.
3. Entrega automática da notificação original do boleto 45122752.
4. Homologação financeira controlada em produção, condicionada à autorização expressa futura.
5. Ciclo completo de devolução Pix de plano elegível na Efí.
6. Comprovante bancário e conciliação do reembolso de boleto com extrato real.
7. Estorno efetivo de cartão após cobrança paga e capturada.

Referências técnicas: [RLS no Supabase](https://supabase.com/docs/guides/database/postgres/row-level-security), [notificações Efí](https://dev.efipay.com.br/docs/api-cobrancas/notificacoes/), [ambientes da Vercel](https://vercel.com/docs/deployments/environments).
