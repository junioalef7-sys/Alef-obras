# Homologação integrada dos Blocos 1 e 2 do OBRIX

## Origem e restauração

A base conferida no GitHub foi `01e353a652957ab49a652526a26ebfe841d5f789`, na branch `test/obrix-legal-20261127`. Esse commit identifica a árvore anterior à integração. A implantação anterior foi `dpl_7EMrTGiEihSpcD5T5hdHDFioBKBu`, em `8b32f1e4650c0504738a2effa42f4a657cede04c`. A diferença entre essa implantação e a base do pacote consistia em dois commits de documentação. O projeto Vercel de teste é `obrix-restauracao-app-isolado-20261118`, pertencente à equipe `obrix3`. O banco utilizado foi `xavwkfgrnowmusbkbiea`.

O ZIP exportado em 05/12/2026 continha sete arquivos com CRC válido. Seu SHA-256 é `40365672ce738b538d61fc501a25a61b8891eaf60be4008d6029c0d577df0227`. O SHA-256 do patch é `9fd5d3c7f59b6f47ba700f606ddadae920723b1ecd14c84c98444aa1519681b0`. A verificação com `git apply --check` passou. Os identificadores dos arquivos de origem e os 37 arquivos resultantes coincidiram com o índice completo do patch. A árvore da base é `d568fe5be8d600d2eab5e68802f45e31629db81c`. A árvore reconstruída do pacote antes das adaptações é `2c8ba12b50c22e92918e81eb28c2420db0bca546`.

O manifesto atribui o trabalho local à branch `hml/obrix-consolidacao-b1-b2-20261205`, com cinco commits culminando em `de5060474d01978275c6caf12c18c750fbdac344`. A referência local e esse objeto de commit estavam indisponíveis no GitHub na conferência. O patch comprova os conteúdos e a base compatível. A autenticação da autoria e da cadeia desses cinco commits requer os respectivos objetos Git. A integração no histórico de homologação foi feita por arquivo e tem a base verificada como único pai.

## Correções e decisões de integração

| Área | Correção aplicada e evidência |
| --- | --- |
| Pix e períodos | O cálculo preserva o trial e o período contíguo elegível, períodos pagos vigentes, assinaturas permanentes e cancelamentos programados. Um período futuro com lacuna continua sujeito à sua data de início. A devolução parcial é registrada por identificador e valor inteiro em centavos. A conclusão assistida de uma devolução integral exige duas ou mais devoluções distintas com vínculo financeiro, soma exata e justificativa do operador. |
| Cancelamento e cartão | O prazo contratado é preservado no cancelamento sem reembolso. Reservar e enviar um estorno pode envolver dois operadores autorizados, com um único envio. O encerramento do pedido verifica o estado financeiro confirmado e registra histórico. Uma contestação, uma aprovação ou um envio pendente exigem tratamento próprio. |
| Webhooks e emissão | O webhook de cobranças valida a notificação e limita a leitura a 32 KiB, inclusive por streaming. A emissão usa o sandbox e mantém uma tentativa de resultado incerto em processamento. Os conciliadores têm tempo limite e orçamento de 200 itens por execução. |
| Caixa de entrada Pix | A versão do banco aceitava o ensaio de R$ 1,00, mas recusava identificadores dos planos. A migração acrescenta os valores de R$ 39,90 e R$ 399,00 mediante correspondência com pagamento de homologação, identificador e moeda. A caixa de entrada registra o evento com ativação desabilitada. A fixture de plano falhou na versão anterior e passou após a correção. |
| Simulação e permissões | A classificação de pagamentos aceita o marcador de simulação ausente ou o booleano JSON falso para seguir o fluxo normal. Tipos inconsistentes são tratados como simulados. A mesma regra alcança o finalizador legado de reembolso. A função administrativa que prepara Pix mantém a execução necessária à RPC e valida o operador internamente. A fixture foi executada sob o papel autenticado com operador e com usuário sem essa permissão. |
| Interface e isolamento | O painel de homologação consulta cartão e boleto direto. O Realtime atualiza o pedido da empresa e libera a atualização ao sair da edição. O painel administrativo legado e a área antiga de fotos foram excluídos dos artefatos de teste. O painel de atendimento utilizado pelo cliente e pelo operador continua em `obrix.html`. As telas, temas e navegação aprovados continuam sendo a referência. |
| Divergências remotas | A função de reprocessamento já estava protegida no Supabase. A versão ativa v23 foi incorporada ao código-fonte. Sete migrações históricas e o catálogo sem dados de cinco tabelas e doze funções estão em `supabase/arquivo-hml`. Três funções Pix já existentes foram versionadas, uma delas como modelo com o identificador privado de reserva omitido. |

## Banco e funções verificadas

| Migração no histórico do Supabase | MD5 dos bytes SQL conferido entre o histórico e o arquivo |
| --- | --- |
| `20261205203035` auditoria dos Blocos 1 e 2 | `c5ee6508ba14aaa656755639a4081214` |
| `20261205203246` caixa de entrada Pix de planos | `3d310558df960a38d1ce9a3d40a81b63` |
| `20261205203719` simulação no reembolso legado | `4542e8b91131bf9135b67302c33a7946` |

O nome inicial `20261205120000` dos documentos históricos do exportador corresponde à primeira migração acima. Os sete scripts em `arquivo-hml` registram o histórico já existente. Para auditoria, compare as três migrações novas com `md5(statements[1])` no histórico de migrações da homologação.

| Edge Function | Versão anterior | Versão verificada | Verificação JWT no gateway |
| --- | ---: | ---: | --- |
| `efi-criar-cobranca-link` | 6 | 7 | Ativa |
| `obrix-hml-pix-webhook-inbox-20261119` | 2 | 3 | Autenticação na função |
| `obrix-hml-conciliar-bloco1` | 3 | 4 | Autenticação na função |
| `obrix-hml-reembolso-cartao` | 2 | 3 | Ativa |
| `efi-cobrancas-webhook-hml-20261118` | 26 | 27 | Autenticação na função |
| `efi-criar-pix` | 4 | 5 | Ativa |
| `efi-reconciliar-pix` | 5 | 6 | Ativa |
| `efi-reconciliar-cobranca` | 4 | 5 | Ativa |

Os arquivos de cada pacote foram relidos da versão ativa. Na comparação dos pacotes que usam o módulo compartilhado, o caminho do import foi ajustado à disposição de arquivos do pacote publicado. O catálogo registra as permissões efetivas. A função administrativa pública de conciliação Pix tem privilégio de execução para o papel autenticado e exige autorização interna do operador. Essa combinação merece revisão caso as regras de operadores mudem.

## Resultados reproduzíveis

- O comando `node --test` passou em 115 testes nomeados, sem falhas ou testes pulados. Os arquivos usados foram `homologacao/bloco1/tests/{recebimento,devolucoes}.test.mjs`, `homologacao/bloco2/tests/{sync-pedidos.cjs,auditoria-bloco1-e-bloco2-regressoes.test.mjs}` e os testes `obrix-delete-account-cors`, `obrix-delete-account-storage`, `obrix-excluir-conta-fluxo-seguro`, `obrix-preview-backend-isolation` e `obrix-prepublish-safety-gate` em `tests/*.cjs`. O comando `node homologacao/bloco2/tests/cartao.mjs` passou em outras nove verificações do adaptador com respostas locais controladas. Total de 124 verificações locais. A validação de sintaxe cobriu 24 arquivos de JavaScript/TypeScript.
- As 12 fixtures SQL executadas no Supabase terminaram em `ROLLBACK`. Bloco 1: liquidação, períodos, cancelamento, reembolso terminal e trial limitado. Bloco 2: cancelamentos e reservas, cliente e administrador, Pix, Pix por solicitação, conciliação de boleto, consolidação da auditoria e caixa de entrada Pix dos planos. Essa última também cobre valor divergente e prevenção de ativação.
- Concorrência na caixa de entrada Pix em 05/12/2026 (UTC). A sessão PostgreSQL `2270952` executou de `20:35:27.189826` a `20:35:33.200585`. A sessão `2270953` executou de `20:35:27.192460` a `20:35:34.202990`. Sobreposição de 6,008125 s. Às `20:35:29.426062`, a segunda sessão aguardava `Lock/transactionid` da primeira, segundo `pg_blocking_pids`. Ambas concluíram. Houve um único registro do evento repetido, com `ativar_assinatura=false`. O registro de teste e os agendamentos temporários foram removidos.
- A contagem final coincidiu com a inicial: nove pagamentos Efí, zero aplicados, zero liquidações, duas solicitações e quatro decisões existentes. Restaram zero empresas e zero agendamentos temporários dos ensaios. Os testes internos de cartão e boleto validam as transições administrativas. A confirmação bancária tem os critérios externos abaixo.
- O ensaio físico anterior do protocolo de teste foi preservado. O responsável confirmou Recebida, Em análise e Concluída com iPhone, Android e computador abertos. Nesta consolidação rodaram os testes de regressão do Realtime. A observação física pertence ao ensaio anterior.

## Sete pendências financeiras externas

| Bloco | Evidência que ainda falta para aprovação |
| --- | --- |
| 1 | Autenticação 3DS na Efí. Chamado **Retorno 3DS-13372**, aberto em 05/12/2026, com referência anterior Erro 3DS-13336. |
| 1 | Captura definitiva do cartão da cobrança 45123241. |
| 1 | Entrega automática pela Efí da notificação original do boleto 45122752. |
| 1 | Homologação financeira controlada em produção, sujeita a autorização expressa futura. |
| 2 | Ciclo integral de devolução de um Pix de plano elegível na Efí. |
| 2 | Comprovante bancário e conciliação do reembolso de boleto com extrato real. |
| 2 | Estorno efetivo de cartão após a cobrança atingir o estado pago/capturado. |

Fontes para auditoria: [documentação da Efí sobre cartão](https://dev.efipay.com.br/docs/api-cobrancas/cartao/), [documentação da Efí sobre boleto](https://dev.efipay.com.br/docs/api-cobrancas/boleto/), [migrações de homologação](https://supabase.com/dashboard/project/xavwkfgrnowmusbkbiea/database/migrations), [implantações do projeto Vercel de homologação](https://vercel.com/obrix3/obrix-restauracao-app-isolado-20261118/deployments).
