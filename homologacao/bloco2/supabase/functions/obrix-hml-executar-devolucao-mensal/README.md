# Ensaio mensal Pix de homologação

A versão 4 segue restrita a uma reserva de ensaio do Supabase `xavwkfgrnowmusbkbiea`. O modelo `index.ts.in` substitui o identificador privado por `__ID_RESERVA_HML__`. A fonte mantém as condições originais do ensaio, a verificação do operador e a trava do sandbox.

Para auditoria autorizada, use uma cópia privada do modelo. Preencha o marcador com a referência da versão instalada e ajuste o import `../_shared/cors-hml.mjs` para `./cors-hml.mjs`, conforme a disposição do pacote implantado. O SHA-256 de `index.ts` deve ser `9b85dc0c3ace1e52e06dbb49b26068d1d45df7ad91f081434375eeac4a0bf3d2`, e o de `cors-hml.mjs` deve ser `8dfb845510ad4e7021d465e66685eabdebaf2141061a4b5da49c20023364ac58`. Os hashes da versão 3 constam no ponto de restauração `41e9047a`.

A função mensal e `obrix-hml-diagnostico-devolucao` são utilitários temporários do ensaio de R$ 1,00. A retirada está prevista para o encerramento da homologação, após a conciliação das reservas.
