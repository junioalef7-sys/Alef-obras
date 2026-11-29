# Encerramento dos dois achados financeiros • 29/11/2026

Parecer: ambos aprovados na homologação xavwkfgrnowmusbkbiea. Migração conferida: 20261129060530. A definição instalada contém a verificação do estado persistido do reembolso e o limite do trial pelo cancelamento. O histórico dos 43 testes (33 + 10), duas regressões antes/depois e três fixtures SQL foi conferido em RESULTADOS.md, commit 8bd40831. Essas suítes não foram repetidas nesta retomada.

## Reprocessamento concorrente da mesma devolução
| Job | PID | Início UTC | Fim UTC | Resultado |
|---|---|---|---|---|
| 6 | 1472914 | 11:17:53.194313 | 11:18:09.228885 | succeeded |
| 7 | 1472915 | 11:17:53.194836 | 11:18:01.219806 | succeeded |

Sobreposição de 8,024970 s. pg_blocking_pids confirmou o PID 1472914 aguardando 1472915 em Lock/transactionid. Depois dos commits havia uma única devolução de 3990 centavos, pagamento reembolsado, aplicado_em nulo, período inicial e final nulos. As duas sessões reprocessaram um reembolso previamente registrado.

## Limpeza transacional
Removidos exclusivamente a devolução unica, o pagamento 2032b017-75c2-4691-a149-db3b83ecb344, a assinatura 93f089e2-3544-487d-b711-95525f6a5035 e a empresa de ensaio b9653653-382b-42bb-abb6-4e949fa43236. A transação conferiu os vínculos e a ausência de dependências adicionais antes da remoção dos pais. Consulta posterior: 0 linhas para cada um dos quatro registros e 0 agendamentos de ensaio ativos. Histórico de execução do cron preservado.
A impressão digital das demais assinaturas, obtida por md5 sobre as linhas completas ordenadas por id, foi a35171e6d0f05c50c5bc8b5d3b39f5cf antes e depois da limpeza. Permaneceram 9 pagamentos Efí, 0 aplicados e 0 liquidações do Bloco 1. Nenhuma operação na Efí ou publicação no ambiente oficial.