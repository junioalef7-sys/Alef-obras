# Bloco 2 do OBRIX • relatório para auditoria independente • 05/12/2026

**Parecer:** fluxos internos aprovados no alcance abaixo. A liberação financeira integral e o aceite físico do fluxo de solicitações continuam em aberto. Auditoria preparada para o Google Antigravity; nenhum dado pessoal, segredo ou documento bancário acompanha este relatório.

## Base e método
Repositório junioalef7-sys/Alef-obras, branch test/obrix-legal-20261127. Código avaliado: 8b32f1e4650c0504738a2effa42f4a657cede04c. Deploy HML dpl_7EMrTGiEihSpcD5T5hdHDFioBKBu, READY no mesmo commit. Supabase xavwkfgrnowmusbkbiea. Restaurador histórico do Bloco 1: 0b089f62. Conferência documental e consultas no banco de homologação. Nenhuma suíte aprovada foi reexecutada e nenhuma cobrança foi emitida. A documentação deste parecer não modifica o código do preview.

Migrações do Bloco 2 encontradas: 20261129112306 (cancelamento e reservas), 20261129112420 (envio único de cartão), 20261129112619 (recibo Pix), 20261129114036 (solicitações e comprovantes), 20261129114212 (encerramento de pedido Pix conciliado).

## Matriz de evidências
| Item | Resultado e limite | Artefato na pasta homologacao/bloco2 |
|---|---|---|
| Mensal/anual | Aprovado no banco: decisão, preservação do prazo, encerramento após vencimento, reexecução idempotente e preservação de renovados e permanentes. Nenhum vínculo recorrente observado nas assinaturas HML. | tests/cancelamentos_e_reservas.rollback.sql |
| Cliente e administrador | Proprietário, outra empresa e operador exercitados como authenticated. Leitura/decisão protegidas. Histórico de duas transições únicas; pedido repetido bloqueado inclusive para o mesmo vencimento após conclusão. | tests/cliente_admin.rollback.sql |
| Pix parcial/integral | Parcial preserva período e pedido em análise. Integral exige soma confirmada e reserva vinculada; identificador, E2E e valor conferidos. Reexecução gera uma conclusão. Ciclo externo de plano pago ainda não comprovado. | tests/pix_solicitacao.rollback.sql; homologacao/bloco1/tests/liquidacao.rollback.sql |
| Boleto | Procedimento administrativo aprovado em transação desfeita. PDF privado com digest, referência e valor. Falta de documento ou divergência impede concluir. Anexo e conciliação repetidos são idempotentes; reversão e histórico são atômicos. Documento e extrato de teste não são prova de devolução bancária. | tests/boleto_conciliacao.rollback.sql |
| Cartão | Adaptador e bloqueio de segunda tentativa validados em nove cenários locais. Reserva, consulta autenticada e envio restrito ao sandbox. HTTP de aceitação não confirma estorno. | tests/cartao.mjs; supabase/functions/obrix-hml-reembolso-cartao/ |
| Sincronização | Duas verificações automatizadas da inscrição/atualização, com três contextos JS e transporte controlado, aprovadas. O protocolo 81f8f0d4 foi encontrado em recebida, com zero decisões. Não há aprovação física documentada das três transições deste pedido. | tests/sync-pedidos.cjs; EVIDENCIAS_FLUXO_CLIENTE_ADMIN.md |

## Controles reconferidos em 05/12
Tabela de pedidos publicada no Realtime. Papel anon sem execução da conciliação de boleto. Papel authenticated sem leitura direta dos comprovantes e sem execução da reserva de envio de cartão. Nove pagamentos Efí no cadastro de assinaturas, zero aplicados. Zero reservas de cobrança, comprovantes ou empresas B2 ROLLBACK remanescentes. As contagens não incluem a assinatura temporariamente configurada na conta de teste para a observação física; consultar o registro de encerramento deste ensaio. Resultados anteriores preservados: 43/43 testes financeiros, nove cenários do adaptador de cartão e os testes transacionais listados acima.

## Itens não aprovados
Sem regressão nova comprovada nesta conferência. Pendente local: aceite físico das transições Recebida → Em análise → Concluída no iPhone, Android e computador, sem recarga. Pendências financeiras do Bloco 2: confirmação da devolução Pix de plano elegível, comprovante real e conciliação bancária de boleto, estorno efetivo de cartão após captura.
Bloco 1: (1) autenticação 3DS — novo chamado **Retorno 3DS-13372**, aberto em 05/12/2026 conforme informado pelo titular; referência anterior Erro 3DS-13336; (2) captura definitiva do cartão; (3) entrega automática da notificação original do boleto; (4) homologação financeira controlada em produção, condicionada a autorização futura.

## Referências
[Fluxo cliente e administrador](EVIDENCIAS_FLUXO_CLIENTE_ADMIN.md) · [Resultados dos cancelamentos](RESULTADOS_20261129.md) · [Procedimento oficial de cartão](https://dev.efipay.com.br/docs/api-cobrancas/cartao/) · [Devoluções de boletos](https://sejaefi.com.br/central-de-ajuda/gestao-de-cobrancas/fazer-devolucao-de-pagamento-cartao-de-credito).
