-- Referência DDL de homologação (sem dados). Destino de reconstrução: banco de ensaio vazio.
-- Pré-requisitos da plataforma: PostgreSQL 17, Auth, Vault e papéis Supabase.
-- O segredo do cron fica no Vault e é provisionado separadamente. Não reexecutar como migração incremental.
BEGIN;
SET LOCAL search_path = public, pg_catalog;
DO $guard$
BEGIN
  IF to_regclass('public.assinaturas') IS NOT NULL OR to_regnamespace('obrix_admin_hml') IS NOT NULL THEN
    RAISE EXCEPTION 'Esta referência exige um destino vazio';
  END IF;
END $guard$;
CREATE SCHEMA obrix_admin_hml AUTHORIZATION postgres;
CREATE SCHEMA IF NOT EXISTS private AUTHORIZATION postgres;
REVOKE ALL ON SCHEMA obrix_admin_hml, private FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE ON SCHEMA obrix_admin_hml TO authenticated, service_role;
GRANT USAGE ON SCHEMA private TO authenticated;

CREATE TABLE obrix_admin_hml.cancelamentos_programados (
  solicitacao_id uuid NOT NULL,
  assinatura_id uuid NOT NULL,
  operador_id uuid NOT NULL,
  registrado_em timestamp with time zone DEFAULT now() NOT NULL,
  acesso_ate timestamp with time zone NOT NULL,
  justificativa text NOT NULL,
  CONSTRAINT cancelamentos_programados_justificativa_check CHECK (((char_length(justificativa) >= 10) AND (char_length(justificativa) <= 2000))),
  CONSTRAINT cancelamentos_programados_pkey PRIMARY KEY (solicitacao_id)
);
ALTER TABLE obrix_admin_hml.cancelamentos_programados OWNER TO postgres;
ALTER TABLE obrix_admin_hml.cancelamentos_programados ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.cancelamentos_programados FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT (acesso_ate), SELECT (assinatura_id), SELECT (registrado_em) ON TABLE obrix_admin_hml.cancelamentos_programados TO service_role;

CREATE TABLE obrix_admin_hml.comprovantes_boleto (
  solicitacao_id uuid NOT NULL,
  pagamento_id uuid NOT NULL,
  referencia text NOT NULL,
  centavos integer NOT NULL,
  arquivo bytea NOT NULL,
  sha256 text NOT NULL,
  operador_id uuid NOT NULL,
  registrado_em timestamp with time zone DEFAULT now() NOT NULL,
  conciliado_em timestamp with time zone,
  conciliado_por uuid,
  CONSTRAINT comprovantes_boleto_centavos_check CHECK ((centavos > 0)),
  CONSTRAINT comprovantes_boleto_pagamento_id_key UNIQUE (pagamento_id),
  CONSTRAINT comprovantes_boleto_pkey PRIMARY KEY (solicitacao_id),
  CONSTRAINT comprovantes_boleto_referencia_key UNIQUE (referencia),
  CONSTRAINT comprovantes_boleto_sha256_key UNIQUE (sha256)
);
ALTER TABLE obrix_admin_hml.comprovantes_boleto OWNER TO postgres;
ALTER TABLE obrix_admin_hml.comprovantes_boleto ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.comprovantes_boleto FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE obrix_admin_hml.confirmacoes_reembolso (
  solicitacao_id uuid NOT NULL,
  pagamento_id uuid NOT NULL,
  devolucao_id text NOT NULL,
  e2eid text NOT NULL,
  valor numeric(12,2) NOT NULL,
  confirmado_em timestamp with time zone DEFAULT now() NOT NULL,
  finalizado_em timestamp with time zone,
  resultado jsonb,
  CONSTRAINT confirmacoes_reembolso_devolucao_id_key UNIQUE (devolucao_id),
  CONSTRAINT confirmacoes_reembolso_pagamento_id_key UNIQUE (pagamento_id),
  CONSTRAINT confirmacoes_reembolso_pkey PRIMARY KEY (solicitacao_id),
  CONSTRAINT confirmacoes_reembolso_valor_check CHECK ((valor > (0)::numeric))
);
ALTER TABLE obrix_admin_hml.confirmacoes_reembolso OWNER TO postgres;
ALTER TABLE obrix_admin_hml.confirmacoes_reembolso ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.confirmacoes_reembolso FROM PUBLIC, anon, authenticated, service_role;
GRANT INSERT, SELECT, UPDATE ON TABLE obrix_admin_hml.confirmacoes_reembolso TO service_role;

CREATE TABLE obrix_admin_hml.decisoes (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  solicitacao_id uuid NOT NULL,
  operador_id uuid NOT NULL,
  anterior text NOT NULL,
  novo text NOT NULL,
  justificativa text NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT decisoes_pkey PRIMARY KEY (id)
);
ALTER TABLE obrix_admin_hml.decisoes OWNER TO postgres;
ALTER TABLE obrix_admin_hml.decisoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.decisoes FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE obrix_admin_hml.decisoes TO authenticated;
GRANT INSERT ON TABLE obrix_admin_hml.decisoes TO service_role;

CREATE TABLE obrix_admin_hml.devolucoes_pix (
  solicitacao_id uuid NOT NULL,
  pagamento_id uuid NOT NULL,
  devolucao_id text NOT NULL,
  e2eid text NOT NULL,
  valor numeric(12,2) NOT NULL,
  operador_id uuid NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT devolucoes_pix_devolucao_id_check CHECK ((devolucao_id ~ '^[a-zA-Z0-9]{1,35}$'::text)),
  CONSTRAINT devolucoes_pix_devolucao_id_key UNIQUE (devolucao_id),
  CONSTRAINT devolucoes_pix_pagamento_id_key UNIQUE (pagamento_id),
  CONSTRAINT devolucoes_pix_pkey PRIMARY KEY (solicitacao_id),
  CONSTRAINT devolucoes_pix_valor_check CHECK ((valor > (0)::numeric))
);
ALTER TABLE obrix_admin_hml.devolucoes_pix OWNER TO postgres;
ALTER TABLE obrix_admin_hml.devolucoes_pix ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.devolucoes_pix FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE obrix_admin_hml.devolucoes_pix TO service_role;

CREATE TABLE obrix_admin_hml.operadores (
  user_id uuid NOT NULL,
  CONSTRAINT operadores_pkey PRIMARY KEY (user_id)
);
ALTER TABLE obrix_admin_hml.operadores OWNER TO postgres;
ALTER TABLE obrix_admin_hml.operadores ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.operadores FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE obrix_admin_hml.pendencias_conciliacao (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  assinatura_id uuid NOT NULL,
  motivo text NOT NULL,
  referencia_fim timestamp with time zone NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  resolvido_em timestamp with time zone,
  CONSTRAINT pendencias_conciliacao_assinatura_id_motivo_referencia_fim_key UNIQUE (assinatura_id, motivo, referencia_fim),
  CONSTRAINT pendencias_conciliacao_pkey PRIMARY KEY (id)
);
ALTER TABLE obrix_admin_hml.pendencias_conciliacao OWNER TO postgres;
ALTER TABLE obrix_admin_hml.pendencias_conciliacao ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.pendencias_conciliacao FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE obrix_admin_hml.reservas_reembolso_cobrancas (
  pagamento_id uuid NOT NULL,
  solicitacao_id uuid NOT NULL,
  operador_id uuid NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  metodo text NOT NULL,
  centavos integer NOT NULL,
  cobranca_id text NOT NULL,
  envio_em timestamp with time zone,
  envio_operador_id uuid,
  CONSTRAINT reservas_reembolso_cobrancas_centavos_check CHECK ((centavos > 0)),
  CONSTRAINT reservas_reembolso_cobrancas_cobranca_id_key UNIQUE (cobranca_id),
  CONSTRAINT reservas_reembolso_cobrancas_metodo_check CHECK ((metodo = ANY (ARRAY['boleto'::text, 'cartao'::text]))),
  CONSTRAINT reservas_reembolso_cobrancas_pkey PRIMARY KEY (pagamento_id),
  CONSTRAINT reservas_reembolso_cobrancas_solicitacao_id_key UNIQUE (solicitacao_id)
);
ALTER TABLE obrix_admin_hml.reservas_reembolso_cobrancas OWNER TO postgres;
ALTER TABLE obrix_admin_hml.reservas_reembolso_cobrancas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE obrix_admin_hml.reservas_reembolso_cobrancas FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.obrix_hml_efi_cobrancas_inbox (
  token text NOT NULL,
  recebido_em timestamp with time zone DEFAULT now() NOT NULL,
  ultima_tentativa_em timestamp with time zone,
  tentativas integer DEFAULT 0 NOT NULL,
  processado boolean DEFAULT false NOT NULL,
  processado_em timestamp with time zone,
  erro text,
  CONSTRAINT obrix_hml_efi_cobrancas_inbox_pkey PRIMARY KEY (token),
  CONSTRAINT obrix_hml_efi_cobrancas_inbox_tentativas_check CHECK ((tentativas >= 0)),
  CONSTRAINT obrix_hml_efi_cobrancas_inbox_token_check CHECK (((char_length(token) >= 8) AND (char_length(token) <= 320)))
);
ALTER TABLE private.obrix_hml_efi_cobrancas_inbox OWNER TO postgres;
ALTER TABLE private.obrix_hml_efi_cobrancas_inbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.obrix_hml_efi_cobrancas_inbox FROM PUBLIC, anon, authenticated, service_role;
CREATE INDEX obrix_hml_efi_inbox_pending ON private.obrix_hml_efi_cobrancas_inbox USING btree (recebido_em) WHERE (processado IS FALSE);

CREATE TABLE private.obrix_hml_liquidacoes_v1 (
  pagamento_id uuid NOT NULL,
  origem text NOT NULL,
  referencia text NOT NULL,
  valor_centavos integer NOT NULL,
  confirmado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT obrix_hml_liquidacoes_v1_origem_check CHECK ((origem = ANY (ARRAY['pix-h'::text, 'cobrancas-h'::text]))),
  CONSTRAINT obrix_hml_liquidacoes_v1_origem_referencia_key UNIQUE (origem, referencia),
  CONSTRAINT obrix_hml_liquidacoes_v1_pkey PRIMARY KEY (pagamento_id),
  CONSTRAINT obrix_hml_liquidacoes_v1_valor_centavos_check CHECK ((valor_centavos = ANY (ARRAY[3990, 39900])))
);
ALTER TABLE private.obrix_hml_liquidacoes_v1 OWNER TO postgres;
ALTER TABLE private.obrix_hml_liquidacoes_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.obrix_hml_liquidacoes_v1 FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.obrix_hml_pix_devolucoes (
  pagamento_id uuid NOT NULL,
  devolucao_id text NOT NULL,
  e2eid text NOT NULL,
  centavos integer NOT NULL,
  registrado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT obrix_hml_pix_devolucoes_centavos_check CHECK ((centavos > 0)),
  CONSTRAINT obrix_hml_pix_devolucoes_devolucao_id_check CHECK ((devolucao_id ~ '^[A-Za-z0-9]{1,35}$'::text)),
  CONSTRAINT obrix_hml_pix_devolucoes_e2eid_check CHECK ((e2eid ~ '^E[A-Za-z0-9]{31}$'::text)),
  CONSTRAINT obrix_hml_pix_devolucoes_e2eid_devolucao_id_key UNIQUE (e2eid, devolucao_id),
  CONSTRAINT obrix_hml_pix_devolucoes_pkey PRIMARY KEY (pagamento_id, devolucao_id)
);
ALTER TABLE private.obrix_hml_pix_devolucoes OWNER TO postgres;
ALTER TABLE private.obrix_hml_pix_devolucoes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.obrix_hml_pix_devolucoes FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE private.pagamento_eventos (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  pagamento_id uuid,
  provedor text NOT NULL,
  evento_id text NOT NULL,
  tipo text,
  payload jsonb DEFAULT '{}'::jsonb NOT NULL,
  processado boolean DEFAULT false NOT NULL,
  erro text,
  recebido_em timestamp with time zone DEFAULT now() NOT NULL,
  processado_em timestamp with time zone,
  CONSTRAINT pagamento_eventos_pkey PRIMARY KEY (id),
  CONSTRAINT pagamento_eventos_provedor_evento_id_key UNIQUE (provedor, evento_id)
);
ALTER TABLE private.pagamento_eventos OWNER TO postgres;
ALTER TABLE private.pagamento_eventos ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.pagamento_eventos FROM PUBLIC, anon, authenticated, service_role;
CREATE INDEX pagamento_eventos_pagamento_fk_idx ON private.pagamento_eventos USING btree (pagamento_id);

CREATE TABLE public.assinaturas (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  empresa_id uuid NOT NULL,
  plano text DEFAULT 'teste'::text NOT NULL,
  status text DEFAULT 'teste'::text NOT NULL,
  trial_inicio timestamp with time zone DEFAULT now() NOT NULL,
  trial_fim timestamp with time zone DEFAULT (now() + '7 days'::interval) NOT NULL,
  periodo_inicio timestamp with time zone,
  periodo_fim timestamp with time zone,
  provedor_pagamento text,
  provedor_cliente_id text,
  provedor_assinatura_id text,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  trial_iniciado_em timestamp with time zone,
  CONSTRAINT assinaturas_check CHECK ((trial_fim >= trial_inicio)),
  CONSTRAINT assinaturas_check1 CHECK (((periodo_fim IS NULL) OR (periodo_inicio IS NULL) OR (periodo_fim >= periodo_inicio))),
  CONSTRAINT assinaturas_empresa_id_key UNIQUE (empresa_id),
  CONSTRAINT assinaturas_pkey PRIMARY KEY (id),
  CONSTRAINT assinaturas_plano_check CHECK ((plano = ANY (ARRAY['teste'::text, 'mensal'::text, 'anual'::text, 'permanente'::text]))),
  CONSTRAINT assinaturas_status_check CHECK ((status = ANY (ARRAY['teste'::text, 'ativo'::text, 'vencido'::text, 'cancelado'::text, 'inadimplente'::text])))
);
ALTER TABLE public.assinaturas OWNER TO postgres;
ALTER TABLE public.assinaturas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.assinaturas FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.assinaturas TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.assinaturas TO service_role;
CREATE INDEX assinaturas_status_idx ON public.assinaturas USING btree (status);

CREATE TABLE public.empresas (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  nome text NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT empresas_pkey PRIMARY KEY (id)
);
ALTER TABLE public.empresas OWNER TO postgres;
ALTER TABLE public.empresas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.empresas FROM PUBLIC, anon, authenticated, service_role;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.empresas TO service_role;

CREATE TABLE public.obrix_hml_efi_cartao_ensaio (
  id integer DEFAULT 1 NOT NULL,
  estado text NOT NULL,
  charge_id text,
  total_centavos integer DEFAULT 3990 NOT NULL,
  status_efi text,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT obrix_hml_efi_cartao_ensaio_charge_id_check CHECK (((charge_id IS NULL) OR (charge_id ~ '^[0-9]{1,20}$'::text))),
  CONSTRAINT obrix_hml_efi_cartao_ensaio_charge_id_key UNIQUE (charge_id),
  CONSTRAINT obrix_hml_efi_cartao_ensaio_estado_check CHECK ((estado = ANY (ARRAY['criando'::text, 'criada'::text, 'erro_efi'::text, 'inconclusiva'::text]))),
  CONSTRAINT obrix_hml_efi_cartao_ensaio_id_check CHECK ((id = 1)),
  CONSTRAINT obrix_hml_efi_cartao_ensaio_pkey PRIMARY KEY (id),
  CONSTRAINT obrix_hml_efi_cartao_ensaio_total_centavos_check CHECK ((total_centavos = 3990))
);
ALTER TABLE public.obrix_hml_efi_cartao_ensaio OWNER TO postgres;
ALTER TABLE public.obrix_hml_efi_cartao_ensaio ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.obrix_hml_efi_cartao_ensaio FROM PUBLIC, anon, authenticated, service_role;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.obrix_hml_efi_cartao_ensaio TO service_role;

CREATE TABLE public.obrix_hml_efi_link_ensaio (
  id integer DEFAULT 1 NOT NULL,
  estado text NOT NULL,
  charge_id text,
  total_centavos integer DEFAULT 3990 NOT NULL,
  status_efi text,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT obrix_hml_efi_link_ensaio_charge_id_check CHECK (((charge_id IS NULL) OR (charge_id ~ '^[0-9]{1,20}$'::text))),
  CONSTRAINT obrix_hml_efi_link_ensaio_charge_id_key UNIQUE (charge_id),
  CONSTRAINT obrix_hml_efi_link_ensaio_estado_check CHECK ((estado = ANY (ARRAY['criando'::text, 'criada'::text, 'inconclusiva'::text, 'erro_efi'::text]))),
  CONSTRAINT obrix_hml_efi_link_ensaio_id_check CHECK ((id = 1)),
  CONSTRAINT obrix_hml_efi_link_ensaio_pkey PRIMARY KEY (id),
  CONSTRAINT obrix_hml_efi_link_ensaio_total_centavos_check CHECK ((total_centavos = 3990))
);
ALTER TABLE public.obrix_hml_efi_link_ensaio OWNER TO postgres;
ALTER TABLE public.obrix_hml_efi_link_ensaio ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.obrix_hml_efi_link_ensaio FROM PUBLIC, anon, authenticated, service_role;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.obrix_hml_efi_link_ensaio TO service_role;

CREATE TABLE public.obrix_hml_pix_devolucao_teste (
  pagamento_id uuid NOT NULL,
  e2eid text NOT NULL,
  devolucao_id text NOT NULL,
  valor numeric(12,2) NOT NULL,
  operador_id uuid NOT NULL,
  status text DEFAULT 'preparado'::text NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT obrix_hml_pix_devolucao_teste_devolucao_id_check CHECK ((devolucao_id ~ '^[a-zA-Z0-9]{1,35}$'::text)),
  CONSTRAINT obrix_hml_pix_devolucao_teste_devolucao_id_key UNIQUE (devolucao_id),
  CONSTRAINT obrix_hml_pix_devolucao_teste_e2eid_check CHECK ((e2eid ~ '^E[A-Za-z0-9]{31}$'::text)),
  CONSTRAINT obrix_hml_pix_devolucao_teste_e2eid_key UNIQUE (e2eid),
  CONSTRAINT obrix_hml_pix_devolucao_teste_pkey PRIMARY KEY (pagamento_id),
  CONSTRAINT obrix_hml_pix_devolucao_teste_status_check CHECK ((status = ANY (ARRAY['preparado'::text, 'EM_PROCESSAMENTO'::text, 'DEVOLVIDO'::text, 'NAO_REALIZADO'::text]))),
  CONSTRAINT obrix_hml_pix_devolucao_teste_valor_check CHECK ((valor = 1.00))
);
ALTER TABLE public.obrix_hml_pix_devolucao_teste OWNER TO postgres;
ALTER TABLE public.obrix_hml_pix_devolucao_teste ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.obrix_hml_pix_devolucao_teste FROM PUBLIC, anon, authenticated, service_role;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.obrix_hml_pix_devolucao_teste TO service_role;

CREATE TABLE public.obrix_solicitacoes_assinatura (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  user_id uuid NOT NULL,
  empresa_id uuid NOT NULL,
  assinatura_id uuid NOT NULL,
  pagamento_id uuid,
  tipo text NOT NULL,
  status text DEFAULT 'recebida'::text NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT obrix_solicitacoes_assinatura_check CHECK ((((tipo = 'cancelamento'::text) AND (pagamento_id IS NULL)) OR ((tipo = 'reembolso'::text) AND (pagamento_id IS NOT NULL)))),
  CONSTRAINT obrix_solicitacoes_assinatura_pkey PRIMARY KEY (id),
  CONSTRAINT obrix_solicitacoes_assinatura_status_check CHECK ((status = ANY (ARRAY['recebida'::text, 'em_analise'::text, 'concluida'::text, 'indeferida'::text]))),
  CONSTRAINT obrix_solicitacoes_assinatura_tipo_check CHECK ((tipo = ANY (ARRAY['cancelamento'::text, 'reembolso'::text])))
);
ALTER TABLE public.obrix_solicitacoes_assinatura OWNER TO postgres;
ALTER TABLE public.obrix_solicitacoes_assinatura ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.obrix_solicitacoes_assinatura FROM PUBLIC, anon, authenticated, service_role;
GRANT INSERT (assinatura_id), INSERT (empresa_id), INSERT (pagamento_id), INSERT (tipo), INSERT (user_id), SELECT ON TABLE public.obrix_solicitacoes_assinatura TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.obrix_solicitacoes_assinatura TO service_role;
CREATE UNIQUE INDEX obrix_solic_cancel_unico ON public.obrix_solicitacoes_assinatura USING btree (assinatura_id) WHERE ((tipo = 'cancelamento'::text) AND (status = ANY (ARRAY['recebida'::text, 'em_analise'::text])));
CREATE UNIQUE INDEX obrix_solic_reembolso_unico ON public.obrix_solicitacoes_assinatura USING btree (pagamento_id) WHERE ((tipo = 'reembolso'::text) AND (status = ANY (ARRAY['recebida'::text, 'em_analise'::text, 'concluida'::text])));

CREATE TABLE public.pagamentos_assinatura (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  empresa_id uuid NOT NULL,
  assinatura_id uuid NOT NULL,
  provedor text NOT NULL,
  metodo text NOT NULL,
  plano text NOT NULL,
  status text DEFAULT 'criado'::text NOT NULL,
  valor numeric(12,2) NOT NULL,
  moeda text DEFAULT 'BRL'::text NOT NULL,
  idempotency_key text NOT NULL,
  provedor_pagamento_id text,
  provedor_preferencia_id text,
  checkout_url text,
  pix_copia_cola text,
  boleto_url text,
  vencimento timestamp with time zone,
  aprovado_em timestamp with time zone,
  aplicado_em timestamp with time zone,
  detalhes jsonb DEFAULT '{}'::jsonb NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  provedor_recurso_tipo text,
  periodo_concedido_inicio timestamp with time zone,
  periodo_concedido_fim timestamp with time zone,
  revertido_em timestamp with time zone,
  CONSTRAINT pagamentos_assinatura_idempotency_key_key UNIQUE (idempotency_key),
  CONSTRAINT pagamentos_assinatura_metodo_check CHECK ((metodo = ANY (ARRAY['pix'::text, 'boleto'::text, 'cartao'::text]))),
  CONSTRAINT pagamentos_assinatura_pkey PRIMARY KEY (id),
  CONSTRAINT pagamentos_assinatura_plano_check CHECK ((plano = ANY (ARRAY['mensal'::text, 'anual'::text]))),
  CONSTRAINT pagamentos_assinatura_provedor_recurso_tipo_check CHECK (((provedor_recurso_tipo IS NULL) OR (provedor_recurso_tipo = ANY (ARRAY['payment_link'::text, 'checkout'::text, 'payment'::text, 'pix_qrcode'::text, 'pix_cob'::text])))),
  CONSTRAINT pagamentos_assinatura_status_check CHECK ((status = ANY (ARRAY['criado'::text, 'pendente'::text, 'processando'::text, 'aprovado'::text, 'rejeitado'::text, 'cancelado'::text, 'expirado'::text, 'reembolsado'::text, 'estornado'::text]))),
  CONSTRAINT pagamentos_assinatura_valor_check CHECK ((valor > (0)::numeric))
);
ALTER TABLE public.pagamentos_assinatura OWNER TO postgres;
ALTER TABLE public.pagamentos_assinatura ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.pagamentos_assinatura FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.pagamentos_assinatura TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.pagamentos_assinatura TO service_role;
CREATE INDEX pagamentos_assinatura_assinatura_fk_idx ON public.pagamentos_assinatura USING btree (assinatura_id);
CREATE INDEX pagamentos_assinatura_empresa_idx ON public.pagamentos_assinatura USING btree (empresa_id, criado_em DESC);
CREATE INDEX pagamentos_assinatura_empresa_status_idx ON public.pagamentos_assinatura USING btree (empresa_id, status, criado_em DESC);
CREATE INDEX pagamentos_assinatura_status_idx ON public.pagamentos_assinatura USING btree (status, criado_em DESC);
CREATE UNIQUE INDEX pagamentos_assinatura_provedor_pagamento_unique ON public.pagamentos_assinatura USING btree (provedor, provedor_pagamento_id) WHERE (provedor_pagamento_id IS NOT NULL);
CREATE UNIQUE INDEX pagamentos_assinatura_recurso_unique ON public.pagamentos_assinatura USING btree (provedor, provedor_recurso_tipo, provedor_preferencia_id) WHERE (provedor_preferencia_id IS NOT NULL);

CREATE TABLE public.perfis (
  id uuid NOT NULL,
  empresa_id uuid,
  nome text,
  email text,
  papel text DEFAULT 'proprietario'::text NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT perfis_papel_check CHECK ((papel = ANY (ARRAY['proprietario'::text, 'administrador'::text, 'usuario'::text]))),
  CONSTRAINT perfis_pkey PRIMARY KEY (id)
);
ALTER TABLE public.perfis OWNER TO postgres;
ALTER TABLE public.perfis ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.perfis FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.perfis TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.perfis TO service_role;
CREATE INDEX perfis_empresa_id_idx ON public.perfis USING btree (empresa_id);

CREATE TABLE public.planos_assinatura (
  codigo text NOT NULL,
  nome text NOT NULL,
  descricao text,
  valor numeric(10,2) NOT NULL,
  periodo text NOT NULL,
  ativo boolean DEFAULT true NOT NULL,
  destaque boolean DEFAULT false NOT NULL,
  ordem integer DEFAULT 0 NOT NULL,
  criado_em timestamp with time zone DEFAULT now() NOT NULL,
  atualizado_em timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT planos_assinatura_periodo_check CHECK ((periodo = ANY (ARRAY['mensal'::text, 'anual'::text]))),
  CONSTRAINT planos_assinatura_pkey PRIMARY KEY (codigo),
  CONSTRAINT planos_assinatura_valor_check CHECK ((valor > (0)::numeric))
);
ALTER TABLE public.planos_assinatura OWNER TO postgres;
ALTER TABLE public.planos_assinatura ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.planos_assinatura FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON TABLE public.planos_assinatura TO authenticated;
GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE public.planos_assinatura TO service_role;

ALTER TABLE obrix_admin_hml.cancelamentos_programados ADD CONSTRAINT cancelamentos_programados_assinatura_id_fkey FOREIGN KEY (assinatura_id) REFERENCES assinaturas(id);
ALTER TABLE obrix_admin_hml.cancelamentos_programados ADD CONSTRAINT cancelamentos_programados_solicitacao_id_fkey FOREIGN KEY (solicitacao_id) REFERENCES obrix_solicitacoes_assinatura(id);
ALTER TABLE obrix_admin_hml.comprovantes_boleto ADD CONSTRAINT comprovantes_boleto_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE obrix_admin_hml.comprovantes_boleto ADD CONSTRAINT comprovantes_boleto_solicitacao_id_fkey FOREIGN KEY (solicitacao_id) REFERENCES obrix_solicitacoes_assinatura(id);
ALTER TABLE obrix_admin_hml.confirmacoes_reembolso ADD CONSTRAINT confirmacoes_reembolso_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE obrix_admin_hml.confirmacoes_reembolso ADD CONSTRAINT confirmacoes_reembolso_solicitacao_id_fkey FOREIGN KEY (solicitacao_id) REFERENCES obrix_solicitacoes_assinatura(id);
ALTER TABLE obrix_admin_hml.decisoes ADD CONSTRAINT decisoes_solicitacao_id_fkey FOREIGN KEY (solicitacao_id) REFERENCES obrix_solicitacoes_assinatura(id);
ALTER TABLE obrix_admin_hml.devolucoes_pix ADD CONSTRAINT devolucoes_pix_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE obrix_admin_hml.devolucoes_pix ADD CONSTRAINT devolucoes_pix_solicitacao_id_fkey FOREIGN KEY (solicitacao_id) REFERENCES obrix_solicitacoes_assinatura(id);
ALTER TABLE obrix_admin_hml.operadores ADD CONSTRAINT operadores_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE obrix_admin_hml.pendencias_conciliacao ADD CONSTRAINT pendencias_conciliacao_assinatura_id_fkey FOREIGN KEY (assinatura_id) REFERENCES assinaturas(id);
ALTER TABLE obrix_admin_hml.reservas_reembolso_cobrancas ADD CONSTRAINT reservas_reembolso_cobrancas_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE obrix_admin_hml.reservas_reembolso_cobrancas ADD CONSTRAINT reservas_reembolso_cobrancas_solicitacao_id_fkey FOREIGN KEY (solicitacao_id) REFERENCES obrix_solicitacoes_assinatura(id);
ALTER TABLE private.obrix_hml_liquidacoes_v1 ADD CONSTRAINT obrix_hml_liquidacoes_v1_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE private.obrix_hml_pix_devolucoes ADD CONSTRAINT obrix_hml_pix_devolucoes_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE private.pagamento_eventos ADD CONSTRAINT pagamento_eventos_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id) ON DELETE SET NULL;
ALTER TABLE public.assinaturas ADD CONSTRAINT assinaturas_empresa_id_fkey FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE;
ALTER TABLE public.obrix_hml_pix_devolucao_teste ADD CONSTRAINT obrix_hml_pix_devolucao_teste_operador_id_fkey FOREIGN KEY (operador_id) REFERENCES auth.users(id);
ALTER TABLE public.obrix_hml_pix_devolucao_teste ADD CONSTRAINT obrix_hml_pix_devolucao_teste_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE public.obrix_solicitacoes_assinatura ADD CONSTRAINT obrix_solicitacoes_assinatura_assinatura_id_fkey FOREIGN KEY (assinatura_id) REFERENCES assinaturas(id);
ALTER TABLE public.obrix_solicitacoes_assinatura ADD CONSTRAINT obrix_solicitacoes_assinatura_pagamento_id_fkey FOREIGN KEY (pagamento_id) REFERENCES pagamentos_assinatura(id);
ALTER TABLE public.obrix_solicitacoes_assinatura ADD CONSTRAINT obrix_solicitacoes_assinatura_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE public.pagamentos_assinatura ADD CONSTRAINT pagamentos_assinatura_assinatura_id_fkey FOREIGN KEY (assinatura_id) REFERENCES assinaturas(id) ON DELETE CASCADE;
ALTER TABLE public.pagamentos_assinatura ADD CONSTRAINT pagamentos_assinatura_empresa_id_fkey FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE;
ALTER TABLE public.perfis ADD CONSTRAINT perfis_empresa_id_fkey FOREIGN KEY (empresa_id) REFERENCES empresas(id) ON DELETE CASCADE;
ALTER TABLE public.perfis ADD CONSTRAINT perfis_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
CREATE OR REPLACE FUNCTION private.obrix_hml_eh_simulado(p_detalhes jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  select coalesce(p_detalhes ? 'simulado', false)
     and (p_detalhes->'simulado') is distinct from 'false'::jsonb
$function$
;
ALTER FUNCTION private.obrix_hml_eh_simulado(p_detalhes jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION private.obrix_hml_eh_simulado(p_detalhes jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.obrix_hml_eh_simulado(p_detalhes jsonb) TO service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.autorizado()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$select exists(select 1 from obrix_admin_hml.operadores where user_id=auth.uid())$function$
;
ALTER FUNCTION obrix_admin_hml.autorizado() OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.autorizado() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.autorizado() TO authenticated;

CREATE OR REPLACE FUNCTION obrix_admin_hml.bloquear_cancelamento_repetido()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 -- Só examina o contrato do proprietário autenticado. As políticas da tabela validam o INSERT.
 if exists(select 1 from public.perfis where id=auth.uid() and empresa_id=new.empresa_id and papel='proprietario') then
   perform 1 from public.assinaturas where id=new.assinatura_id and empresa_id=new.empresa_id for update;
   if exists(select 1 from public.assinaturas a join obrix_admin_hml.cancelamentos_programados c on c.assinatura_id=a.id and c.acesso_ate=a.periodo_fim
      where a.id=new.assinatura_id and a.empresa_id=new.empresa_id) then
     raise exception 'Cancelamento já registrado para este vencimento' using errcode='23505';
   end if;
 end if;
 return new;
end $function$
;
ALTER FUNCTION obrix_admin_hml.bloquear_cancelamento_repetido() OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.bloquear_cancelamento_repetido() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.concluir_solicitacoes_cartao()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  pedido record;
  total integer := 0;
begin
  for pedido in
    select s.id, coalesce(r.envio_operador_id, r.operador_id) as operador_id
    from public.obrix_solicitacoes_assinatura s
    join public.pagamentos_assinatura p on p.id = s.pagamento_id and p.assinatura_id = s.assinatura_id and p.empresa_id = s.empresa_id
    join obrix_admin_hml.reservas_reembolso_cobrancas r on r.solicitacao_id = s.id and r.pagamento_id = p.id
    where s.tipo = 'reembolso' and s.status = 'em_analise'
      and p.status = 'reembolsado' and p.revertido_em is not null
      and p.provedor = 'efi' and p.metodo = 'cartao'
      and not private.obrix_hml_eh_simulado(p.detalhes)
      and p.detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
      and r.metodo = 'cartao' and r.cobranca_id = p.provedor_pagamento_id
      and r.centavos = p.valor * 100 and r.envio_em is not null
    order by s.criado_em, s.id
    limit 100
    for update of s skip locked
  loop
    update public.obrix_solicitacoes_assinatura set status = 'concluida' where id = pedido.id;
    insert into obrix_admin_hml.decisoes(solicitacao_id, operador_id, anterior, novo, justificativa)
      values (pedido.id, pedido.operador_id, 'em_analise', 'concluida', 'Conciliação automática do estorno integral de cartão confirmado pela Efí e vinculado à reserva de envio.');
    total := total + 1;
  end loop;
  return total;
end $function$
;
ALTER FUNCTION obrix_admin_hml.concluir_solicitacoes_cartao() OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.concluir_solicitacoes_cartao() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.concluir_solicitacoes_pix()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  pedido record;
  total integer := 0;
begin
  for pedido in
    select s.id, d.operador_id
    from public.obrix_solicitacoes_assinatura s
    join public.pagamentos_assinatura p on p.id = s.pagamento_id and p.assinatura_id = s.assinatura_id and p.empresa_id = s.empresa_id
    join obrix_admin_hml.devolucoes_pix d on d.solicitacao_id = s.id and d.pagamento_id = p.id
    join private.obrix_hml_pix_devolucoes f on f.pagamento_id = p.id and f.devolucao_id = d.devolucao_id and f.e2eid = d.e2eid and f.centavos = d.valor * 100
    where s.tipo = 'reembolso' and s.status = 'em_analise'
      and p.status = 'reembolsado' and p.revertido_em is not null
      and p.provedor = 'efi' and p.metodo = 'pix'
      and not private.obrix_hml_eh_simulado(p.detalhes)
      and p.detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
      and p.valor * 100 = (select sum(x.centavos) from private.obrix_hml_pix_devolucoes x where x.pagamento_id = p.id)
    order by s.criado_em, s.id
    limit 100
    for update of s skip locked
  loop
    update public.obrix_solicitacoes_assinatura set status = 'concluida' where id = pedido.id;
    insert into obrix_admin_hml.decisoes(solicitacao_id, operador_id, anterior, novo, justificativa)
      values (pedido.id, pedido.operador_id, 'em_analise', 'concluida', 'Conciliação automática da devolução integral Pix vinculada à reserva administrativa.');
    total := total + 1;
  end loop;
  return total;
end $function$
;
ALTER FUNCTION obrix_admin_hml.concluir_solicitacoes_pix() OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.concluir_solicitacoes_pix() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.decidir(p_id uuid, p_status text, p_justificativa text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare antigo text;
begin
if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
if p_status is null or p_status not in ('em_analise','indeferida') or p_justificativa is null or char_length(trim(p_justificativa)) not between 10 and 2000 then raise exception 'Decisão inválida'; end if;
select status into antigo from public.obrix_solicitacoes_assinatura where id=p_id for update;
if antigo is null or antigo not in ('recebida','em_analise') or antigo=p_status then raise exception 'Transição inválida'; end if;
update public.obrix_solicitacoes_assinatura set status=p_status where id=p_id;
insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(p_id,auth.uid(),antigo,p_status,trim(p_justificativa));
end $function$
;
ALTER FUNCTION obrix_admin_hml.decidir(p_id uuid, p_status text, p_justificativa text) OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.decidir(p_id uuid, p_status text, p_justificativa text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.decidir(p_id uuid, p_status text, p_justificativa text) TO authenticated;

CREATE OR REPLACE FUNCTION obrix_admin_hml.encerrar_cancelamentos_vencidos()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  a public.assinaturas%rowtype;
  total integer := 0;
  tem_legado boolean;
begin
  for a in
    select x.* from public.assinaturas x
    where x.status = 'ativo' and x.plano in ('mensal', 'anual')
      and x.provedor_assinatura_id is null and x.periodo_fim <= now()
      and exists (select 1 from obrix_admin_hml.cancelamentos_programados c where c.assinatura_id = x.id and c.acesso_ate = x.periodo_fim)
    order by x.periodo_fim, x.id
    limit 100
    for update of x skip locked
  loop
    select exists (
      select 1 from public.pagamentos_assinatura p
      where p.empresa_id = a.empresa_id and p.assinatura_id = a.id
        and p.status = 'aprovado' and p.aplicado_em is not null and p.revertido_em is null
        and p.periodo_concedido_fim is null
    ) into tem_legado;

    if tem_legado then
      insert into obrix_admin_hml.pendencias_conciliacao(assinatura_id, motivo, referencia_fim)
        values (a.id, 'cancelamento_vencido_com_pagamento_legado_sem_fim', a.periodo_fim)
        on conflict (assinatura_id, motivo, referencia_fim) do nothing;
      continue;
    end if;

    if exists (
      select 1 from public.pagamentos_assinatura p
      where p.empresa_id = a.empresa_id and p.assinatura_id = a.id
        and p.status = 'aprovado' and p.aplicado_em is not null and p.revertido_em is null
        and p.periodo_concedido_inicio <= now() and p.periodo_concedido_fim > now()
    ) then
      continue;
    end if;

    update public.assinaturas set status = 'cancelado', atualizado_em = now() where id = a.id;
    total := total + 1;
  end loop;
  return total;
end $function$
;
ALTER FUNCTION obrix_admin_hml.encerrar_cancelamentos_vencidos() OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.encerrar_cancelamentos_vencidos() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.finalizar_reembolso(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c obrix_admin_hml.confirmacoes_reembolso%rowtype; s public.obrix_solicitacoes_assinatura%rowtype; pg public.pagamentos_assinatura%rowtype; a public.assinaturas%rowtype; d obrix_admin_hml.devolucoes_pix%rowtype; ranges tstzrange[]; limite timestamptz; fim_teste timestamptz; plano_restante text; provedor_restante text; v_resultado jsonb; acao text; ts timestamptz:=now();
begin
select * into c from obrix_admin_hml.confirmacoes_reembolso where solicitacao_id=p_id for update;
if c.solicitacao_id is null then raise exception 'Confirmação financeira ausente'; end if;
if c.finalizado_em is not null then return c.resultado; end if;
select * into s from public.obrix_solicitacoes_assinatura where id=p_id for update;
select * into d from obrix_admin_hml.devolucoes_pix where solicitacao_id=p_id;
if s.tipo is distinct from 'reembolso' or s.status is distinct from 'em_analise' or s.pagamento_id is distinct from c.pagamento_id or d.pagamento_id is distinct from c.pagamento_id or d.devolucao_id is distinct from c.devolucao_id or d.e2eid is distinct from c.e2eid or d.valor is distinct from c.valor then raise exception 'Vínculo de devolução divergente'; end if;
select * into pg from public.pagamentos_assinatura where id=c.pagamento_id and assinatura_id=s.assinatura_id and empresa_id=s.empresa_id for update;
if pg.id is null or pg.provedor<>'efi' or pg.metodo<>'pix' or pg.status<>'aprovado' or pg.valor is distinct from c.valor or pg.provedor_pagamento_id is distinct from c.e2eid or pg.aplicado_em is null or pg.revertido_em is not null or lower(coalesce(pg.detalhes->>'homologacao_teste','false'))<>'true' or obrix_admin_hml.simulacao_legada(pg.detalhes) then raise exception 'Pagamento comercial de ensaio incompatível'; end if;
select * into a from public.assinaturas where id=s.assinatura_id and empresa_id=s.empresa_id for update;
if a.id is null then raise exception 'Assinatura não localizada'; end if;
select coalesce(array_agg(case when x.periodo_concedido_inicio is null or x.periodo_concedido_fim is null or x.periodo_concedido_inicio>=x.periodo_concedido_fim then null else tstzrange(x.periodo_concedido_inicio,x.periodo_concedido_fim,'[)') end),array[]::tstzrange[]) into ranges from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.id<>pg.id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null;
-- Uma renovação válida posterior ao agendamento substitui o limite original.
-- O próprio pagamento revertido não é uma renovação remanescente.
select cp.acesso_ate into limite
from obrix_admin_hml.cancelamentos_programados cp
where cp.assinatura_id = a.id and not exists (
  select 1 from public.pagamentos_assinatura x
  where x.empresa_id = a.empresa_id and x.assinatura_id = a.id and x.id <> pg.id
    and x.aplicado_em > cp.registrado_em and x.revertido_em is null and x.status = 'aprovado'
)
order by cp.registrado_em desc limit 1;
if a.trial_fim > ts and (a.trial_inicio is null or a.trial_inicio <= ts) then
  fim_teste := least(a.trial_fim, limite);
end if;
v_resultado := obrix_admin_hml.planejar_reversao(ts, fim_teste, a.plano = 'permanente', ranges);
if a.plano <> 'permanente' and limite is not null then
  if limite <= ts then
    v_resultado := jsonb_build_object('acao', 'limitar_acesso');
  elsif v_resultado->>'acao' = 'preservar_periodos' then
    if limite <= (v_resultado->>'inicio')::timestamptz then
      v_resultado := jsonb_build_object('acao', case when fim_teste > ts then 'retornar_teste' else 'limitar_acesso' end);
    else
      v_resultado := v_resultado || jsonb_build_object('fim', least(limite, (v_resultado->>'fim')::timestamptz));
    end if;
  end if;
end if;
acao:=v_resultado->>'acao';
if acao='revisao_manual' then return v_resultado; end if;
if acao='preservar_periodos' then
select x.plano,x.provedor into plano_restante,provedor_restante from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.id<>pg.id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null and x.periodo_concedido_inicio <= greatest(ts, (v_resultado->>'inicio')::timestamptz) and x.periodo_concedido_fim > greatest(ts, (v_resultado->>'inicio')::timestamptz) order by x.periodo_concedido_inicio desc,x.id limit 1;
if plano_restante is null then raise exception 'Plano restante não identificado'; end if;
update public.assinaturas set plano=plano_restante,status='ativo',periodo_inicio=(v_resultado->>'inicio')::timestamptz,periodo_fim=(v_resultado->>'fim')::timestamptz,provedor_pagamento=provedor_restante,atualizado_em=ts where id=a.id;
elsif acao='retornar_teste' then update public.assinaturas set plano='teste',status='teste',trial_fim=fim_teste,periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=ts where id=a.id;
elsif acao='limitar_acesso' then update public.assinaturas set status='cancelado',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=ts where id=a.id;
elsif acao<>'preservar_permanente' then raise exception 'Ação desconhecida'; end if;
update public.pagamentos_assinatura set status='reembolsado',revertido_em=ts where id=pg.id;
update public.obrix_solicitacoes_assinatura set status='concluida' where id=s.id;
insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(s.id,d.operador_id,'em_analise','concluida','Confirmação financeira vinculada ao pagamento — homologação');
v_resultado:=v_resultado||jsonb_build_object('solicitacao_id',s.id,'pagamento_id',pg.id,'finalizado',true);
update obrix_admin_hml.confirmacoes_reembolso set finalizado_em=ts,resultado=v_resultado where solicitacao_id=s.id;
return v_resultado;
end $function$
;
ALTER FUNCTION obrix_admin_hml.finalizar_reembolso(p_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.finalizar_reembolso(p_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.finalizar_reembolso(p_id uuid) TO service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.listar()
 RETURNS TABLE(id uuid, user_id uuid, tipo text, status text, criado_em timestamp with time zone, nome text, email text, valor numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$begin if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if; return query select s.id,s.user_id,s.tipo,s.status,s.criado_em,p.nome,u.email::text,pg.valor from public.obrix_solicitacoes_assinatura s left join public.perfis p on p.id=s.user_id left join auth.users u on u.id=s.user_id left join public.pagamentos_assinatura pg on pg.id=s.pagamento_id and pg.empresa_id=s.empresa_id order by s.criado_em desc limit 500; end $function$
;
ALTER FUNCTION obrix_admin_hml.listar() OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.listar() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.listar() TO authenticated;

CREATE OR REPLACE FUNCTION obrix_admin_hml.planejar_reversao(p_agora timestamp with time zone, p_trial_fim timestamp with time zone, p_permanente boolean, p_periodos tstzrange[])
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare r tstzrange; inicio timestamptz; fim timestamptz; anterior timestamptz; lacuna boolean=false;
begin
if p_agora is null or p_permanente is null or p_periodos is null then raise exception 'Parâmetros inválidos'; end if;
if p_permanente then return jsonb_build_object('acao','preservar_permanente'); end if;
for r in select x from unnest(p_periodos) x order by lower(x),upper(x) loop
 if r is null or isempty(r) or lower_inf(r) or upper_inf(r) then return jsonb_build_object('acao','revisao_manual'); end if;
 if upper(r)<=p_agora then continue; end if;
 if inicio is null then inicio=lower(r); fim=upper(r);
 else if lower(r)>fim then lacuna=true; end if; fim=greatest(fim,upper(r)); end if;
end loop;
if lacuna or (inicio is not null and inicio>p_agora and (p_trial_fim is null or p_trial_fim<inicio)) then return jsonb_build_object('acao','revisao_manual','motivo','periodos_descontinuos'); end if;
if inicio is not null then return jsonb_build_object('acao','preservar_periodos','inicio',inicio,'fim',fim); end if;
if p_trial_fim>p_agora then return jsonb_build_object('acao','retornar_teste'); end if;
return jsonb_build_object('acao','limitar_acesso');
end $function$
;
ALTER FUNCTION obrix_admin_hml.planejar_reversao(p_agora timestamp with time zone, p_trial_fim timestamp with time zone, p_permanente boolean, p_periodos tstzrange[]) OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.planejar_reversao(p_agora timestamp with time zone, p_trial_fim timestamp with time zone, p_permanente boolean, p_periodos tstzrange[]) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.planejar_reversao(p_agora timestamp with time zone, p_trial_fim timestamp with time zone, p_permanente boolean, p_periodos tstzrange[]) TO service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.preparar_pix(p_id uuid)
 RETURNS TABLE(devolucao_id text, e2eid text, valor numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.obrix_solicitacoes_assinatura%rowtype;
  pg public.pagamentos_assinatura%rowtype;
  v numeric;
  recibo text;
  l private.obrix_hml_liquidacoes_v1%rowtype;
  existing obrix_admin_hml.devolucoes_pix%rowtype;
begin
  if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode = '42501'; end if;
  select * into s from public.obrix_solicitacoes_assinatura where id = p_id for update;
  if s.id is null or s.tipo <> 'reembolso' or s.status <> 'em_analise' then raise exception 'Solicitação não está em análise'; end if;
  select * into pg from public.pagamentos_assinatura where id = s.pagamento_id and empresa_id = s.empresa_id and assinatura_id = s.assinatura_id for update;
  if pg.id is null or pg.provedor <> 'efi' or pg.metodo <> 'pix' or pg.status <> 'aprovado'
     or pg.revertido_em is not null or pg.aplicado_em is null or pg.detalhes->>'homologacao_teste' is distinct from 'true' then
    raise exception 'Pagamento Pix Efí de homologação não elegível';
  end if;
  if private.obrix_hml_eh_simulado(pg.detalhes) then raise exception 'Pagamento simulado não elegível para devolução'; end if;
  select * into l from private.obrix_hml_liquidacoes_v1 where pagamento_id = pg.id;
  if found then
    if l.origem <> 'pix-h' or l.valor_centavos <> pg.valor * 100 or l.referencia !~ '^E[A-Za-z0-9]{31}$'
       or pg.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or pg.moeda is distinct from 'BRL' then
      raise exception 'Recibo Pix incompatível';
    end if;
    recibo := l.referencia;
    v := l.valor_centavos / 100.0;
  else
    recibo := pg.provedor_pagamento_id;
    if coalesce(recibo, '') !~ '^E[A-Za-z0-9]{31}$' then raise exception 'Recibo Pix ausente'; end if;
    if coalesce(pg.detalhes->>'efi_valor_cobrado', '') !~ '^[0-9]+([.][0-9]{1,2})?$' then raise exception 'Valor Efí não confirmado'; end if;
    v := (pg.detalhes->>'efi_valor_cobrado')::numeric;
  end if;
  if v <= 0 or v > pg.valor then raise exception 'Valor incompatível'; end if;
  select * into existing from obrix_admin_hml.devolucoes_pix d where d.pagamento_id = pg.id;
  if existing.solicitacao_id is not null and existing.solicitacao_id <> s.id then raise exception 'Pagamento já reservado para devolução'; end if;
  if existing.solicitacao_id is null then
    insert into obrix_admin_hml.devolucoes_pix(solicitacao_id, pagamento_id, devolucao_id, e2eid, valor, operador_id)
      values (s.id, pg.id, replace(s.id::text, '-', ''), recibo, v, auth.uid());
  end if;
  return query select d.devolucao_id, d.e2eid, d.valor from obrix_admin_hml.devolucoes_pix d where d.solicitacao_id = s.id;
end $function$
;
ALTER FUNCTION obrix_admin_hml.preparar_pix(p_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.preparar_pix(p_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.preparar_pix(p_id uuid) TO authenticated;

CREATE OR REPLACE FUNCTION obrix_admin_hml.programar_cancelamento(p_id uuid, p_justificativa text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.obrix_solicitacoes_assinatura%rowtype; a public.assinaturas%rowtype; c obrix_admin_hml.cancelamentos_programados%rowtype;
begin
if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
if p_justificativa is null or char_length(trim(p_justificativa)) not between 10 and 2000 then raise exception 'Justificativa inválida'; end if;
select * into s from public.obrix_solicitacoes_assinatura where id=p_id for update;
if s.id is null or s.tipo is distinct from 'cancelamento' then raise exception 'Solicitação de cancelamento inválida'; end if;
select * into c from obrix_admin_hml.cancelamentos_programados where solicitacao_id=p_id;
if c.solicitacao_id is not null then return jsonb_build_object('acesso_ate',c.acesso_ate,'ja_programado',true); end if;
if s.status is distinct from 'em_analise' then raise exception 'Solicitação deve estar em análise'; end if;
select * into a from public.assinaturas where id=s.assinatura_id and empresa_id=s.empresa_id for update;
if a.id is null or a.plano not in ('mensal','anual') or a.status<>'ativo' or a.periodo_fim is null then raise exception 'Assinatura incompatível'; end if;
if a.provedor_assinatura_id is not null then raise exception 'Renovação vinculada ao provedor: revisão necessária'; end if;
insert into obrix_admin_hml.cancelamentos_programados(solicitacao_id,assinatura_id,operador_id,acesso_ate,justificativa) values(s.id,a.id,auth.uid(),a.periodo_fim,trim(p_justificativa));
update public.obrix_solicitacoes_assinatura set status='concluida' where id=s.id;
insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(s.id,auth.uid(),'em_analise','concluida',trim(p_justificativa));
return jsonb_build_object('acesso_ate',a.periodo_fim,'ja_programado',false);
end $function$
;
ALTER FUNCTION obrix_admin_hml.programar_cancelamento(p_id uuid, p_justificativa text) OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.programar_cancelamento(p_id uuid, p_justificativa text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.programar_cancelamento(p_id uuid, p_justificativa text) TO authenticated;

CREATE OR REPLACE FUNCTION obrix_admin_hml.simulacao_legada(p_detalhes jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
RETURN private.obrix_hml_eh_simulado(p_detalhes)
;
ALTER FUNCTION obrix_admin_hml.simulacao_legada(p_detalhes jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION obrix_admin_hml.simulacao_legada(p_detalhes jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION obrix_admin_hml.simulacao_legada(p_detalhes jsonb) TO service_role;

CREATE OR REPLACE FUNCTION private.obrix_aplicar_pagamento_assinatura_hml_ensaio(p_pagamento_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pag public.pagamentos_assinatura%rowtype;
  v_ass public.assinaturas%rowtype;
  v_base timestamptz;
  v_inicio timestamptz;
  v_fim timestamptz;
  v_preco numeric;
begin
  select * into v_pag
  from public.pagamentos_assinatura
  where id = p_pagamento_id
  for update;

  if not found then
    raise exception 'Pagamento não encontrado.';
  end if;

  if v_pag.aplicado_em is not null and v_pag.revertido_em is null then
    return jsonb_build_object(
      'ok', true,
      'ja_aplicado', true,
      'pagamento_id', v_pag.id,
      'periodo_concedido_inicio', v_pag.periodo_concedido_inicio,
      'periodo_concedido_fim', v_pag.periodo_concedido_fim
    );
  end if;

  if v_pag.status <> 'aprovado' then
    raise exception 'Pagamento ainda não foi confirmado pelo provedor.';
  end if;

  -- Nao transformar cobranca simulada nem valor parcial em assinatura paga.
  if v_pag.moeda <> 'BRL' then
    raise exception 'Moeda do pagamento nao corresponde ao catalogo de planos.';
  end if;

  if lower(coalesce(v_pag.detalhes->>'simulado','false')) in ('true','1','sim','yes') then
    raise exception 'Pagamentos simulados nao concedem acesso ao plano.';
  end if;

  -- Isolado: recebimentos simulados pela Efi nao concedem acesso ao plano.
  if lower(coalesce(v_pag.detalhes->>'homologacao_teste','false')) in ('true','1','sim','yes') then
    raise exception 'Pagamento de homologacao nao concede acesso ao plano.';
  end if;

  -- Atestar que o valor efetivamente cobrado e o valor do plano coincidem.
  if v_pag.provedor = 'efi' and (v_pag.detalhes->>'efi_valor_cobrado') is not null then
    if ((v_pag.detalhes->>'efi_valor_cobrado')::numeric) is distinct from v_pag.valor then
      raise exception 'Valor efetivamente cobrado na Efi diferente do valor do plano.';
    end if;
  end if;

  select pl.valor into v_preco
    from public.planos_assinatura pl
   where pl.codigo = v_pag.plano and pl.ativo = true
   for share;

  if v_preco is null or v_pag.valor <> v_preco then
    raise exception 'Valor de pagamento nao corresponde ao preco integral do plano.';
  end if;


  select * into v_ass
  from public.assinaturas
  where id = v_pag.assinatura_id
    and empresa_id = v_pag.empresa_id
  for update;

  if not found then
    raise exception 'Assinatura não encontrada para este pagamento.';
  end if;

  -- Evita downgrade da assinatura permanente na confirmação de pagamentos antigos.
  if v_ass.plano = 'permanente' and v_ass.status = 'ativo' then
    update public.pagamentos_assinatura
       set aplicado_em = now(),
           aprovado_em = coalesce(aprovado_em, now()),
           periodo_concedido_inicio = null,
           periodo_concedido_fim = null,
           revertido_em = null
     where id = v_pag.id;
    return jsonb_build_object('ok', true, 'acesso_permanente', true,
                              'pagamento_id', v_pag.id, 'empresa_id', v_pag.empresa_id);
  end if;

  if v_ass.status = 'ativo'
     and v_ass.periodo_fim is not null
     and v_ass.periodo_fim > now() then
    v_base := v_ass.periodo_fim;
    v_inicio := coalesce(v_ass.periodo_inicio, now());
  elsif v_ass.status = 'teste' and v_ass.trial_fim > now() then
    v_base := v_ass.trial_fim;
    v_inicio := v_ass.trial_fim;
  else
    v_base := now();
    v_inicio := now();
  end if;

  if v_pag.plano = 'anual' then
    v_fim := v_base + interval '1 year';
  else
    v_fim := v_base + interval '1 month';
  end if;

  update public.assinaturas
  set plano = v_pag.plano,
      status = 'ativo',
      periodo_inicio = v_inicio,
      periodo_fim = v_fim,
      provedor_pagamento = v_pag.provedor,
      atualizado_em = now()
  where id = v_ass.id;

  update public.pagamentos_assinatura
  set aplicado_em = now(),
      aprovado_em = coalesce(aprovado_em, now()),
      periodo_concedido_inicio = v_base,
      periodo_concedido_fim = v_fim,
      revertido_em = null
  where id = v_pag.id;

  return jsonb_build_object(
    'ok', true,
    'ja_aplicado', false,
    'pagamento_id', v_pag.id,
    'empresa_id', v_pag.empresa_id,
    'plano', v_pag.plano,
    'periodo_inicio', v_inicio,
    'periodo_fim', v_fim,
    'periodo_concedido_inicio', v_base,
    'periodo_concedido_fim', v_fim
  );
end;
$function$
;
ALTER FUNCTION private.obrix_aplicar_pagamento_assinatura_hml_ensaio(p_pagamento_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION private.obrix_aplicar_pagamento_assinatura_hml_ensaio(p_pagamento_id uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.obrix_hml_recalcular_apos_reversao(p pagamentos_assinatura)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  a public.assinaturas%rowtype;
  vigente tstzrange;
  plano_atual text;
  limite timestamptz;
  agora timestamptz := now();
  faixas tstzmultirange;
begin
  select * into strict a from public.assinaturas where id = p.assinatura_id and empresa_id = p.empresa_id for update;
  if not exists (select 1 from private.obrix_hml_liquidacoes_v1 where pagamento_id = p.id) then
    raise exception 'Liquidação ausente';
  end if;
  update public.pagamentos_assinatura set revertido_em = agora where id = p.id and revertido_em is null;
  if a.plano = 'permanente' then return; end if;

  if exists (
    select 1 from public.pagamentos_assinatura x
    where x.assinatura_id = a.id and x.empresa_id = a.empresa_id
      and x.status = 'aprovado' and x.aplicado_em is not null and x.revertido_em is null
      and (x.periodo_concedido_inicio is null or x.periodo_concedido_fim is null or x.periodo_concedido_inicio >= x.periodo_concedido_fim)
  ) then
    raise exception 'Período legado exige conciliação';
  end if;

  select range_agg(tstzrange(x.periodo_concedido_inicio, x.periodo_concedido_fim, '[)'))
    into faixas
  from public.pagamentos_assinatura x
  where x.assinatura_id = a.id and x.empresa_id = a.empresa_id
    and x.status = 'aprovado' and x.aplicado_em is not null and x.revertido_em is null;

  -- Caso 1: período pago cobrindo diretamente o instante atual.
  select r into vigente from unnest(coalesce(faixas, '{}'::tstzmultirange)) r where r @> agora;

  -- Caso 2 (A1): durante trial vigente, preservar período pago contíguo ao fim do trial
  -- sem antecipar períodos futuros isolados com lacuna.
  if vigente is null and a.trial_fim is not null and a.trial_fim > agora
     and (a.trial_inicio is null or a.trial_inicio <= agora) and faixas is not null then
    select r into vigente
    from unnest(faixas) r
    where r @> a.trial_fim or lower(r) = a.trial_fim
    order by lower(r) asc
    limit 1;
  end if;

  select c.acesso_ate into limite
  from obrix_admin_hml.cancelamentos_programados c
  where c.assinatura_id = a.id
    and not exists (
      select 1 from public.pagamentos_assinatura x
      where x.assinatura_id = a.id and x.empresa_id = a.empresa_id
        and x.aplicado_em > c.registrado_em and x.revertido_em is null and x.status = 'aprovado'
    )
  order by c.registrado_em desc
  limit 1;

  if vigente is not null
     and (limite is null or limite > agora)
     and (limite is null or limite > lower(vigente) or lower(vigente) <= agora) then
    select x.plano into strict plano_atual
    from public.pagamentos_assinatura x
    where x.assinatura_id = a.id and x.empresa_id = a.empresa_id
      and x.revertido_em is null and x.status = 'aprovado' and x.aplicado_em is not null
      and x.periodo_concedido_inicio <= greatest(agora, lower(vigente))
      and x.periodo_concedido_fim > greatest(agora, lower(vigente))
    order by x.periodo_concedido_inicio desc, x.id
    limit 1;
    update public.assinaturas
    set plano = plano_atual, status = 'ativo', periodo_inicio = lower(vigente),
        periodo_fim = least(upper(vigente), limite), atualizado_em = agora
    where id = a.id;
  elsif a.trial_fim is not null and a.trial_fim > agora and (limite is null or limite > agora) then
    update public.assinaturas
    set plano = 'teste', status = 'teste', trial_fim = least(a.trial_fim, limite),
        periodo_inicio = null, periodo_fim = null, provedor_pagamento = null, atualizado_em = agora
    where id = a.id;
  else
    update public.assinaturas
    set status = 'cancelado', periodo_inicio = null, periodo_fim = null,
        provedor_pagamento = null, atualizado_em = agora
    where id = a.id;
  end if;
end $function$
;
ALTER FUNCTION private.obrix_hml_recalcular_apos_reversao(p pagamentos_assinatura) OWNER TO postgres;
REVOKE ALL ON FUNCTION private.obrix_hml_recalcular_apos_reversao(p pagamentos_assinatura) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.obrix_hml_validar_emissao_bloco1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a public.assinaturas%rowtype;
begin
 select * into strict a from public.assinaturas where id=new.assinatura_id and empresa_id=new.empresa_id for update;
 if a.plano='permanente' and a.status='ativo' then raise exception 'Plano permanente ativo' using errcode='23514'; end if;
 if exists(select 1 from public.pagamentos_assinatura p where p.empresa_id=new.empresa_id and p.provedor='efi' and p.detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}' and p.status in ('criado','pendente','processando') and (p.vencimento is null or p.vencimento>now())) then raise exception 'Emissão em andamento' using errcode='23505'; end if;
 return new;
end $function$
;
ALTER FUNCTION private.obrix_hml_validar_emissao_bloco1() OWNER TO postgres;
REVOKE ALL ON FUNCTION private.obrix_hml_validar_emissao_bloco1() FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION private.obrix_reverter_pagamento_assinatura_hml_ensaio(p_pagamento_id uuid, p_motivo text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_pag public.pagamentos_assinatura%rowtype;
  v_ass public.assinaturas%rowtype;
  v_novo_fim timestamptz;
  v_outros_validos integer := 0;
  v_agora timestamptz := now();
begin
  select * into v_pag
  from public.pagamentos_assinatura
  where id = p_pagamento_id
  for update;

  if not found then
    raise exception 'Pagamento não encontrado.';
  end if;

  if v_pag.aplicado_em is null then
    return jsonb_build_object('ok', true, 'sem_periodo_aplicado', true, 'pagamento_id', v_pag.id);
  end if;

  if v_pag.revertido_em is not null then
    return jsonb_build_object('ok', true, 'ja_revertido', true, 'pagamento_id', v_pag.id, 'revertido_em', v_pag.revertido_em);
  end if;

  select * into v_ass
  from public.assinaturas
  where id = v_pag.assinatura_id
    and empresa_id = v_pag.empresa_id
  for update;

  if not found then
    raise exception 'Assinatura não encontrada para este pagamento.';
  end if;

  select count(*)::int into v_outros_validos
  from public.pagamentos_assinatura p
  where p.assinatura_id = v_pag.assinatura_id
    and p.id <> v_pag.id
    and p.aplicado_em is not null
    and p.revertido_em is null
    and p.status = 'aprovado';

  if v_ass.periodo_fim is not null then
    if v_pag.plano = 'anual' then
      v_novo_fim := v_ass.periodo_fim - interval '1 year';
    else
      v_novo_fim := v_ass.periodo_fim - interval '1 month';
    end if;
  end if;

  update public.pagamentos_assinatura
  set revertido_em = v_agora,
      detalhes = coalesce(detalhes, '{}'::jsonb) || jsonb_build_object(
        'reversao_assinatura', jsonb_build_object(
          'em', v_agora,
          'motivo', nullif(trim(coalesce(p_motivo, '')), '')
        )
      )
  where id = v_pag.id;

  -- Estorno de cobrança passada não cancela o direito permanente.
  if v_ass.plano = 'permanente' and v_ass.status = 'ativo' then
    return jsonb_build_object('ok', true, 'acesso_permanente', true,
                              'pagamento_id', v_pag.id, 'novo_periodo_fim', null);
  end if;

  if v_outros_validos > 0 then
    update public.assinaturas
    set periodo_fim = case
          when v_novo_fim is null then periodo_fim
          when periodo_inicio is not null and v_novo_fim < periodo_inicio then periodo_inicio
          else v_novo_fim
        end,
        status = 'ativo',
        atualizado_em = v_agora
    where id = v_ass.id;
  elsif v_ass.trial_fim is not null and v_agora < v_ass.trial_fim then
    update public.assinaturas
    set plano = 'teste',
        status = 'teste',
        periodo_inicio = null,
        periodo_fim = null,
        provedor_pagamento = null,
        atualizado_em = v_agora
    where id = v_ass.id;
  else
    update public.assinaturas
    set status = 'cancelado',
        periodo_inicio = null,
        periodo_fim = null,
        provedor_pagamento = null,
        atualizado_em = v_agora
    where id = v_ass.id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'ja_revertido', false,
    'pagamento_id', v_pag.id,
    'outros_pagamentos_validos', v_outros_validos,
    'trial_ainda_valido', (v_ass.trial_fim is not null and v_agora < v_ass.trial_fim),
    'novo_periodo_fim', v_novo_fim
  );
end;
$function$
;
ALTER FUNCTION private.obrix_reverter_pagamento_assinatura_hml_ensaio(p_pagamento_id uuid, p_motivo text) OWNER TO postgres;
REVOKE ALL ON FUNCTION private.obrix_reverter_pagamento_assinatura_hml_ensaio(p_pagamento_id uuid, p_motivo text) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_admin_autorizado()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$select obrix_admin_hml.autorizado()$function$
;
ALTER FUNCTION public.obrix_hml_admin_autorizado() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_admin_autorizado() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_autorizado() TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_autorizado() TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_admin_decidir(p_id uuid, p_status text, p_justificativa text)
 RETURNS void
 LANGUAGE sql
 SET search_path TO ''
AS $function$select obrix_admin_hml.decidir(p_id,p_status,p_justificativa)$function$
;
ALTER FUNCTION public.obrix_hml_admin_decidir(p_id uuid, p_status text, p_justificativa text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_admin_decidir(p_id uuid, p_status text, p_justificativa text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_decidir(p_id uuid, p_status text, p_justificativa text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_decidir(p_id uuid, p_status text, p_justificativa text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_admin_historico(p_id uuid)
 RETURNS TABLE(anterior text, novo text, justificativa text, criado_em timestamp with time zone)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$select d.anterior,d.novo,d.justificativa,d.criado_em from obrix_admin_hml.decisoes d where d.solicitacao_id=p_id and obrix_admin_hml.autorizado() order by d.criado_em desc$function$
;
ALTER FUNCTION public.obrix_hml_admin_historico(p_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_admin_historico(p_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_historico(p_id uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_historico(p_id uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_admin_listar()
 RETURNS TABLE(id uuid, user_id uuid, tipo text, status text, criado_em timestamp with time zone, nome text, email text, valor numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$select * from obrix_admin_hml.listar()$function$
;
ALTER FUNCTION public.obrix_hml_admin_listar() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_admin_listar() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_listar() TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_listar() TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_admin_listar_v2()
 RETURNS TABLE(id uuid, user_id uuid, tipo text, status text, criado_em timestamp with time zone, nome text, email text, valor numeric, metodo text, comprovante boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
select l.*,p.metodo,(c.solicitacao_id is not null) from obrix_admin_hml.listar() l
join public.obrix_solicitacoes_assinatura s on s.id=l.id
left join public.pagamentos_assinatura p on p.id=s.pagamento_id and p.empresa_id=s.empresa_id and p.assinatura_id=s.assinatura_id
left join obrix_admin_hml.comprovantes_boleto c on c.solicitacao_id=s.id order by l.criado_em desc,l.id
$function$
;
ALTER FUNCTION public.obrix_hml_admin_listar_v2() OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_admin_listar_v2() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_listar_v2() TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_admin_listar_v2() TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_aplicar_pagamento_assinatura(p_pagamento_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT private.obrix_aplicar_pagamento_assinatura_hml_ensaio(p_pagamento_id);
$function$
;
ALTER FUNCTION public.obrix_hml_aplicar_pagamento_assinatura(p_pagamento_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_aplicar_pagamento_assinatura(p_pagamento_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_aplicar_pagamento_assinatura(p_pagamento_id uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_boleto_comprovante(p_id uuid, p_referencia text, p_centavos integer, p_pdf text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.obrix_solicitacoes_assinatura%rowtype; r jsonb; b bytea; hash text; ref text:=upper(trim(p_referencia)); c obrix_admin_hml.comprovantes_boleto%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict s from public.obrix_solicitacoes_assinatura where id=p_id and tipo='reembolso' for update;
 if coalesce(ref,'') !~ '^[A-Z0-9][A-Z0-9._/-]{5,99}$' or p_pdf is null or length(p_pdf)>1398104 then raise exception 'Referência ou arquivo inválido'; end if;
 b:=decode(p_pdf,'base64');
 if octet_length(b) not between 8 and 1048576 or substring(b from 1 for 5)<>convert_to('%PDF-','UTF8') then raise exception 'PDF inválido'; end if;
 hash:=encode(sha256(b),'hex');
 select * into c from obrix_admin_hml.comprovantes_boleto where solicitacao_id=s.id;
 if found then
   if c.sha256=hash and c.referencia=ref and c.centavos=p_centavos then return hash; end if;
   raise exception 'Comprovante já registrado'; end if;
 r:=public.obrix_hml_preparar_reembolso_cobranca(p_id);
 if r->>'procedimento' is distinct from 'devolucao_acordada_com_cliente' or (r->>'centavos')::int is distinct from p_centavos then raise exception 'Método ou valor divergente'; end if;
 insert into obrix_admin_hml.comprovantes_boleto(solicitacao_id,pagamento_id,referencia,centavos,arquivo,sha256,operador_id) values(p_id,s.pagamento_id,ref,p_centavos,b,hash,auth.uid());
 return hash;
end $function$
;
ALTER FUNCTION public.obrix_hml_boleto_comprovante(p_id uuid, p_referencia text, p_centavos integer, p_pdf text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_boleto_comprovante(p_id uuid, p_referencia text, p_centavos integer, p_pdf text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_boleto_comprovante(p_id uuid, p_referencia text, p_centavos integer, p_pdf text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_boleto_comprovante(p_id uuid, p_referencia text, p_centavos integer, p_pdf text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_boleto_conciliar(p_id uuid, p_referencia_extrato text, p_centavos_extrato integer)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.obrix_solicitacoes_assinatura%rowtype; c obrix_admin_hml.comprovantes_boleto%rowtype; p public.pagamentos_assinatura%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict s from public.obrix_solicitacoes_assinatura where id=p_id and tipo='reembolso' for update;
 select * into strict c from obrix_admin_hml.comprovantes_boleto where solicitacao_id=p_id and pagamento_id=s.pagamento_id for update;
 if c.referencia is distinct from upper(trim(p_referencia_extrato)) or c.centavos is distinct from p_centavos_extrato then raise exception 'Extrato divergente'; end if;
 if c.conciliado_em is not null then return 'conciliado'; end if;
 perform public.obrix_hml_preparar_reembolso_cobranca(p_id);
 select * into strict p from public.pagamentos_assinatura where id=c.pagamento_id and metodo='boleto' and empresa_id=s.empresa_id and assinatura_id=s.assinatura_id for update;
 perform private.obrix_hml_recalcular_apos_reversao(p);
 update public.pagamentos_assinatura set status='reembolsado',atualizado_em=now() where id=p.id;
 update obrix_admin_hml.comprovantes_boleto set conciliado_em=now(),conciliado_por=auth.uid() where solicitacao_id=p_id;
 update public.obrix_solicitacoes_assinatura set status='concluida' where id=p_id;
 insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(p_id,auth.uid(),'em_analise','concluida','Conciliação administrativa de boleto por comprovante e conferência do extrato na homologação.');
 return 'conciliado';
end $function$
;
ALTER FUNCTION public.obrix_hml_boleto_conciliar(p_id uuid, p_referencia_extrato text, p_centavos_extrato integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_boleto_conciliar(p_id uuid, p_referencia_extrato text, p_centavos_extrato integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_boleto_conciliar(p_id uuid, p_referencia_extrato text, p_centavos_extrato integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_boleto_conciliar(p_id uuid, p_referencia_extrato text, p_centavos_extrato integer) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_boleto_ler_comprovante(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare c obrix_admin_hml.comprovantes_boleto%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict c from obrix_admin_hml.comprovantes_boleto where solicitacao_id=p_id;
 return jsonb_build_object('pdf',encode(c.arquivo,'base64'),'referencia',c.referencia,'centavos',c.centavos,'sha256',c.sha256,'conciliado_em',c.conciliado_em);
end $function$
;
ALTER FUNCTION public.obrix_hml_boleto_ler_comprovante(p_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_boleto_ler_comprovante(p_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_boleto_ler_comprovante(p_id uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_boleto_ler_comprovante(p_id uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_efi_cron_autorizar(p_token text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if (select auth.role()) is distinct from 'service_role'
    or p_token is null
    or p_token !~ '^[0-9a-f]{64}$' then
   return false;
 end if;
 return exists (
   select 1 from vault.decrypted_secrets s
   where s.name='obrix_hml_efi_conciliacao_token' and s.decrypted_secret=p_token
 );
end
$function$
;
ALTER FUNCTION public.obrix_hml_efi_cron_autorizar(p_token text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_efi_cron_autorizar(p_token text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_efi_cron_autorizar(p_token text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_efi_finalizar_notificacao(p_token text, p_erro text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_changed integer;
BEGIN
  UPDATE private.obrix_hml_efi_cobrancas_inbox
  SET processado=(p_erro IS NULL),
      processado_em=CASE WHEN p_erro IS NULL THEN now() ELSE NULL END,
      erro=CASE WHEN p_erro IS NULL THEN NULL ELSE left(p_erro,240) END
  WHERE token=p_token AND processado IS FALSE;
  GET DIAGNOSTICS v_changed=ROW_COUNT;
  RETURN v_changed=1;
END
$function$
;
ALTER FUNCTION public.obrix_hml_efi_finalizar_notificacao(p_token text, p_erro text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_efi_finalizar_notificacao(p_token text, p_erro text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_efi_finalizar_notificacao(p_token text, p_erro text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_efi_listar_notificacoes_pendentes(p_limite integer DEFAULT 20)
 RETURNS TABLE(token text, tentativas integer)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT i.token,i.tentativas
  FROM private.obrix_hml_efi_cobrancas_inbox i
  WHERE i.processado IS FALSE
  ORDER BY i.recebido_em
  LIMIT least(greatest(coalesce(p_limite,20),1),50);
$function$
;
ALTER FUNCTION public.obrix_hml_efi_listar_notificacoes_pendentes(p_limite integer) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_efi_listar_notificacoes_pendentes(p_limite integer) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_efi_listar_notificacoes_pendentes(p_limite integer) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_efi_reservar_notificacao(p_token text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare t text:=trim(coalesce(p_token,''));
begin
 if char_length(t) not between 8 and 320 then raise exception 'Token de notificação inválido.' using errcode='22023'; end if;
 insert into private.obrix_hml_efi_cobrancas_inbox as i(token,ultima_tentativa_em,tentativas) values(t,now(),1)
 on conflict(token) do update set processado=false,processado_em=null,erro=null,ultima_tentativa_em=now(),tentativas=i.tentativas+1;
 return true;
end $function$
;
ALTER FUNCTION public.obrix_hml_efi_reservar_notificacao(p_token text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_efi_reservar_notificacao(p_token text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_efi_reservar_notificacao(p_token text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.pagamentos_assinatura%rowtype;
  novo text;
  estado_norm text := lower(trim(coalesce(p_estado, '')));
begin
  select * into strict p from public.pagamentos_assinatura where id = p_id and empresa_id = p_empresa for update;
  if p.provedor is distinct from 'efi' or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or
     p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or p_cobranca is null or
     p_cobranca is distinct from (case when p.metodo = 'pix' then p.provedor_preferencia_id else p.provedor_pagamento_id end) then
    raise exception 'Cobrança fora do escopo';
  end if;
  novo := case estado_norm
    when 'refunded' then 'reembolsado'
    when 'devolvido' then 'reembolsado'
    when 'contested' then 'estornado'
    when 'canceled' then 'cancelado'
    when 'removida_pelo_usuario_recebedor' then 'cancelado'
    when 'removida_pelo_psp' then 'cancelado'
    when 'expired' then 'expirado'
    when 'unpaid' then 'rejeitado'
    when 'approved' then 'processando'
    when 'identified' then 'processando'
    when 'settled' then 'pendente'
    when 'waiting' then 'pendente'
    when 'ativa' then 'pendente'
    when 'link' then 'pendente'
    when 'new' then 'pendente'
  end;
  if private.obrix_hml_eh_simulado(p.detalhes) then raise exception 'Ensaio simulado'; end if;
  if p.metodo = 'pix' and novo = 'reembolsado' and (select coalesce(sum(centavos), 0) from private.obrix_hml_pix_devolucoes where pagamento_id = p.id) is distinct from p.valor * 100 then
    raise exception 'Devolução integral não comprovada';
  end if;
  if p.metodo = 'pix' and p.aplicado_em is not null and novo in ('estornado', 'cancelado') then
    raise exception 'Reversão Pix exige devolução confirmada';
  end if;
  if novo is null then raise exception 'Estado desconhecido'; end if;
  if p.metodo = 'pix' and novo = 'reembolsado' then
    if p.aplicado_em is not null and p.revertido_em is null then
      perform private.obrix_hml_recalcular_apos_reversao(p);
    end if;
    update public.pagamentos_assinatura set status = novo, atualizado_em = now()
    where id = p.id and status is distinct from novo;
    return;
  end if;
  if p.revertido_em is not null or p.status in ('reembolsado', 'estornado', 'cancelado') then return; end if;
  if p.aplicado_em is not null then
    if novo not in ('reembolsado', 'estornado', 'cancelado') then return; end if;
    perform private.obrix_hml_recalcular_apos_reversao(p);
  end if;
  update public.pagamentos_assinatura set status = novo, atualizado_em = now() where id = p_id and status is distinct from novo;
end $function$
;
ALTER FUNCTION public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_inbox_pix_receber(p_txid text, p_end_to_end_id text, p_valor numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_new uuid;
  v_event text;
  v_previous jsonb;
BEGIN
  -- JWT service_role devidamente validado pelo gateway Supabase.
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Somente o servico autenticado pode registrar eventos Pix de homologacao.';
  END IF;
  IF p_txid ~ '^obrixhml[0-9a-f]{27}$' THEN
    IF p_valor IS DISTINCT FROM 1.00 OR p_end_to_end_id IS NULL OR p_end_to_end_id !~ '^[a-zA-Z0-9]{16,40}$' THEN
      RAISE EXCEPTION 'Ensaio Pix divergente';
    END IF;
  ELSIF p_txid ~ '^obrix[0-9a-f]{30}$' THEN
    IF p_valor IS NULL OR p_valor NOT IN (39.90,399.00) OR p_end_to_end_id IS NULL OR p_end_to_end_id !~ '^E[a-zA-Z0-9]{31}$'
       OR NOT EXISTS (SELECT 1 FROM public.pagamentos_assinatura p WHERE p.provedor='efi' AND p.metodo='pix' AND p.moeda='BRL'
         AND p.valor=p_valor AND p.provedor_preferencia_id=p_txid
         AND p.detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
         AND NOT private.obrix_hml_eh_simulado(p.detalhes)) THEN
      RAISE EXCEPTION 'Evento Pix sem cobrança HML correspondente';
    END IF;
  ELSE
    RAISE EXCEPTION 'TXID fora da homologação';
  END IF;
  v_event := 'pix:' || p_end_to_end_id;
  INSERT INTO private.pagamento_eventos (
    provedor, evento_id, tipo, payload
  ) VALUES (
    'efi_pix_hml', v_event, 'pix_recebido_nao_conciliado',
    jsonb_build_object(
      'txid', p_txid,
      'e2e', p_end_to_end_id,
      'valor', p_valor,
      'simulado', true,
      'verificacao_provedor', 'pendente',
      'ativar_assinatura', false
    )
  )
  ON CONFLICT (provedor,evento_id) DO NOTHING
  RETURNING id INTO v_new;

  IF v_new IS NULL THEN
    SELECT payload INTO v_previous
      FROM private.pagamento_eventos
      WHERE provedor='efi_pix_hml' AND evento_id=v_event;
    IF v_previous IS NULL
       OR v_previous->>'txid' IS DISTINCT FROM p_txid
       OR (v_previous->>'valor')::numeric IS DISTINCT FROM p_valor
    THEN
      RAISE EXCEPTION 'Evento duplicado com dados divergentes.';
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok',true,
    'inserido',v_new IS NOT NULL,
    'estado','recebido_sem_confirmacao_financeira',
    'assinatura_ativada',false
  );
END;
$function$
;
ALTER FUNCTION public.obrix_hml_inbox_pix_receber(p_txid text, p_end_to_end_id text, p_valor numeric) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_inbox_pix_receber(p_txid text, p_end_to_end_id text, p_valor numeric) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_inbox_pix_receber(p_txid text, p_end_to_end_id text, p_valor numeric) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_liquidar_v1(p_id uuid, p_empresa uuid, p_origem text, p_cobranca text, p_referencia text, p_centavos integer, p_moeda text, p_status text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  pag public.pagamentos_assinatura%rowtype;
  ass public.assinaturas%rowtype;
  anterior private.obrix_hml_liquidacoes_v1%rowtype;
  preco numeric;
  inicio timestamptz;
  fim timestamptz;
begin
  select * into strict pag from public.pagamentos_assinatura where id = p_id and empresa_id = p_empresa for update;
  if pag.provedor is distinct from 'efi' or pag.detalhes->>'serie' is distinct from 'bloco1-hml-v1'
     or pag.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or private.obrix_hml_eh_simulado(pag.detalhes)
     or p_moeda is distinct from 'BRL' or pag.moeda is distinct from 'BRL'
     or p_referencia is null or length(trim(p_referencia)) not between 1 and 128 then
    raise exception 'Origem ou moeda inválida';
  end if;
  if pag.metodo = 'pix' and exists (select 1 from private.obrix_hml_pix_devolucoes where pagamento_id = pag.id) then
    raise exception 'Pix com devolução já registrada';
  end if;
  if pag.metodo = 'pix' then
    if p_origem is distinct from 'pix-h' or p_status is distinct from 'CONCLUIDA' or
       p_cobranca is distinct from pag.provedor_preferencia_id or p_cobranca is null or
       p_referencia !~ '^E[0-9A-Za-z]{31}$' then
      raise exception 'Pix sem comprovação integral';
    end if;
  elsif pag.metodo in ('cartao', 'boleto') then
    if p_origem is distinct from 'cobrancas-h' or p_status is distinct from 'paid' or
       p_cobranca is distinct from pag.provedor_pagamento_id or p_referencia is distinct from p_cobranca then
      raise exception 'Cobrança sem liquidação financeira';
    end if;
  else
    raise exception 'Método inválido';
  end if;
  select valor into strict preco from public.planos_assinatura where codigo = pag.plano and ativo for share;
  if p_centavos is distinct from (case pag.plano when 'mensal' then 3990 when 'anual' then 39900 else -1 end)
     or preco * 100 is distinct from p_centavos::numeric or pag.valor is distinct from preco then
    raise exception 'Valor divergente';
  end if;
  if pag.revertido_em is not null or pag.status in ('reembolsado', 'estornado', 'cancelado') then
    raise exception 'Pagamento encerrado';
  end if;
  select * into anterior from private.obrix_hml_liquidacoes_v1 where pagamento_id = p_id;
  if found then
    if anterior.referencia is distinct from p_referencia or anterior.origem is distinct from p_origem then
      raise exception 'Referência divergente';
    end if;
    return jsonb_build_object('aplicado', true, 'duplicado', true);
  end if;
  if pag.aplicado_em is not null then raise exception 'Pagamento já aplicado por outro fluxo'; end if;
  select * into strict ass from public.assinaturas where id = pag.assinatura_id and empresa_id = p_empresa for update;
  insert into private.obrix_hml_liquidacoes_v1(pagamento_id, origem, referencia, valor_centavos)
    values (p_id, p_origem, p_referencia, p_centavos);
  if ass.plano is distinct from 'permanente' then
    inicio := greatest(now(), case when ass.status = 'ativo' then ass.periodo_fim when ass.status = 'teste' then ass.trial_fim end);
    fim := inicio + case when pag.plano = 'anual' then interval '1 year' else interval '1 month' end;
    update public.assinaturas set plano = pag.plano, status = 'ativo',
      periodo_inicio = case when ass.status = 'ativo' and ass.periodo_fim > now() then coalesce(ass.periodo_inicio, inicio) else inicio end,
      periodo_fim = fim, provedor_pagamento = 'efi', atualizado_em = now()
    where id = ass.id;
    -- Limpeza defensiva de eventual flag legada de cancelamento programado na tabela assinaturas (A5 B1).
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'assinaturas' and column_name = 'cancelar_ao_vencimento') then
      execute 'update public.assinaturas set cancelar_ao_vencimento = false where id = $1' using ass.id;
    end if;
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'assinaturas' and column_name = 'cancelamento_programado_em') then
      execute 'update public.assinaturas set cancelamento_programado_em = null where id = $1' using ass.id;
    end if;
  end if;
  update public.pagamentos_assinatura set status = 'aprovado', aprovado_em = now(), aplicado_em = now(),
    periodo_concedido_inicio = inicio, periodo_concedido_fim = fim, atualizado_em = now()
  where id = p_id;
  return jsonb_build_object('aplicado', true, 'duplicado', false, 'periodo_fim', fim);
end $function$
;
ALTER FUNCTION public.obrix_hml_liquidar_v1(p_id uuid, p_empresa uuid, p_origem text, p_cobranca text, p_referencia text, p_centavos integer, p_moeda text, p_status text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_liquidar_v1(p_id uuid, p_empresa uuid, p_origem text, p_cobranca text, p_referencia text, p_centavos integer, p_moeda text, p_status text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_liquidar_v1(p_id uuid, p_empresa uuid, p_origem text, p_cobranca text, p_referencia text, p_centavos integer, p_moeda text, p_status text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.obrix_solicitacoes_assinatura%rowtype;
  p public.pagamentos_assinatura%rowtype;
  d obrix_admin_hml.devolucoes_pix%rowtype;
  just text := trim(coalesce(p_justificativa, ''));
  soma bigint;
  quantidade integer;
begin
  if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode = '42501'; end if;
  if length(just) not between 10 and 2000 then raise exception 'Justificativa obrigatória (10 a 2000 caracteres)'; end if;
  select * into strict s from public.obrix_solicitacoes_assinatura where id = p_id and tipo = 'reembolso' for update;
  select * into strict p from public.pagamentos_assinatura
  where id = s.pagamento_id and empresa_id = s.empresa_id and assinatura_id = s.assinatura_id
    and provedor = 'efi' and metodo = 'pix'
    and not private.obrix_hml_eh_simulado(detalhes)
    and detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
  for update;
  select * into strict d from obrix_admin_hml.devolucoes_pix where solicitacao_id = s.id and pagamento_id = p.id for update;
  if s.status = 'concluida' and p.status = 'reembolsado' and p.revertido_em is not null then
    return 'conciliado';
  end if;
  if s.status <> 'em_analise' then raise exception 'Solicitação incompatível'; end if;
  if p.status <> 'reembolsado' or p.revertido_em is null then raise exception 'Devolução integral Pix ainda não confirmada'; end if;
  select coalesce(sum(f.centavos), 0), count(distinct f.devolucao_id) into soma, quantidade
  from private.obrix_hml_pix_devolucoes f
  where f.pagamento_id = p.id and f.e2eid = d.e2eid;
  if quantidade < 2 or soma is distinct from p.valor * 100 then raise exception 'Soma confirmada de devoluções Pix divergente'; end if;
  update public.obrix_solicitacoes_assinatura set status = 'concluida' where id = s.id;
  insert into obrix_admin_hml.decisoes(solicitacao_id, operador_id, anterior, novo, justificativa)
    values (s.id, auth.uid(), 'em_analise', 'concluida', 'Conciliação administrativa de devolução Pix integral em múltiplas parcelas: ' || just);
  return 'conciliado';
end $function$
;
ALTER FUNCTION public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_preparar_devolucao_pix(p_id uuid)
 RETURNS TABLE(devolucao_id text, e2eid text, valor numeric)
 LANGUAGE sql
 SET search_path TO ''
AS $function$select * from obrix_admin_hml.preparar_pix(p_id)$function$
;
ALTER FUNCTION public.obrix_hml_preparar_devolucao_pix(p_id uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_preparar_devolucao_pix(p_id uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_preparar_devolucao_pix(p_id uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_preparar_devolucao_pix(p_id uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.obrix_solicitacoes_assinatura%rowtype;
  p public.pagamentos_assinatura%rowtype;
  r obrix_admin_hml.reservas_reembolso_cobrancas%rowtype;
  l private.obrix_hml_liquidacoes_v1%rowtype;
begin
  if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode = '42501'; end if;
  select * into strict s from public.obrix_solicitacoes_assinatura where id = p_solicitacao for update;
  if s.tipo <> 'reembolso' or s.status <> 'em_analise' then raise exception 'Solicitação incompatível'; end if;
  select * into strict p from public.pagamentos_assinatura where id = s.pagamento_id and empresa_id = s.empresa_id and assinatura_id = s.assinatura_id for update;
  if p.provedor is distinct from 'efi' or p.metodo not in ('boleto', 'cartao') or p.status is distinct from 'aprovado'
     or p.aplicado_em is null or p.revertido_em is not null or private.obrix_hml_eh_simulado(p.detalhes)
     or p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb
     or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or p.moeda is distinct from 'BRL' then
    raise exception 'Pagamento inelegível';
  end if;
  select * into l from private.obrix_hml_liquidacoes_v1 where pagamento_id = p.id and origem = 'cobrancas-h' and referencia = p.provedor_pagamento_id and valor_centavos = p.valor * 100;
  if l.pagamento_id is null then raise exception 'Liquidação integral ausente'; end if;
  insert into obrix_admin_hml.reservas_reembolso_cobrancas(pagamento_id, solicitacao_id, operador_id, metodo, centavos, cobranca_id)
    values (p.id, s.id, auth.uid(), p.metodo, l.valor_centavos, l.referencia)
    on conflict (pagamento_id) do nothing;
  select * into strict r from obrix_admin_hml.reservas_reembolso_cobrancas where pagamento_id = p.id;
  if r.solicitacao_id <> s.id then raise exception 'Pagamento reservado em outra solicitação'; end if;
  return jsonb_build_object(
    'solicitacao', s.id,
    'procedimento', case p.metodo when 'cartao' then 'estorno_cartao_efi' else 'devolucao_acordada_com_cliente' end,
    'centavos', r.centavos,
    'cobranca_id', r.cobranca_id,
    'estado', 'reservado'
  );
end $function$
;
ALTER FUNCTION public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_programar_cancelamento(p_id uuid, p_justificativa text)
 RETURNS jsonb
 LANGUAGE sql
 SET search_path TO ''
AS $function$select obrix_admin_hml.programar_cancelamento(p_id,p_justificativa)$function$
;
ALTER FUNCTION public.obrix_hml_programar_cancelamento(p_id uuid, p_justificativa text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_programar_cancelamento(p_id uuid, p_justificativa text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_programar_cancelamento(p_id uuid, p_justificativa text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.obrix_hml_programar_cancelamento(p_id uuid, p_justificativa text) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_registrar_devolucoes_pix(p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  p public.pagamentos_assinatura%rowtype;
  d jsonb;
  valor integer;
  total bigint;
  ref text;
begin
  select * into strict p from public.pagamentos_assinatura where id = p_id and empresa_id = p_empresa for update;
  if p.metodo is distinct from 'pix' or p.provedor is distinct from 'efi' or p.moeda is distinct from 'BRL'
     or p.valor <= 0 or p.provedor_preferencia_id is distinct from p_txid or p_txid is null
     or p_e2eid is null or p_e2eid !~ '^E[A-Za-z0-9]{31}$'
     or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1'
     or p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb
     or private.obrix_hml_eh_simulado(p.detalhes) then
    raise exception 'Origem de devolução inválida';
  end if;
  if exists (select 1 from private.obrix_hml_liquidacoes_v1 where pagamento_id = p.id and (referencia <> p_e2eid or origem <> 'pix-h' or valor_centavos <> p.valor * 100))
     or exists (select 1 from private.obrix_hml_pix_devolucoes where pagamento_id = p.id and e2eid <> p_e2eid) then
    raise exception 'Recebimento divergente';
  end if;
  if jsonb_typeof(p_devolucoes) is distinct from 'array' or jsonb_array_length(p_devolucoes) = 0 then
    raise exception 'Devoluções ausentes';
  end if;
  for d in select value from jsonb_array_elements(p_devolucoes) loop
    if d->>'status' is distinct from 'DEVOLVIDO' or coalesce(d->>'centavos', '') !~ '^[1-9][0-9]{0,8}$' then
      raise exception 'Devolução inválida';
    end if;
    valor := (d->>'centavos')::integer;
    ref := d->>'id';
    insert into private.obrix_hml_pix_devolucoes(pagamento_id, devolucao_id, e2eid, centavos)
      values (p.id, ref, p_e2eid, valor)
      on conflict (pagamento_id, devolucao_id) do nothing;
    if not exists (select 1 from private.obrix_hml_pix_devolucoes where pagamento_id = p.id and devolucao_id = ref and centavos = valor and e2eid = p_e2eid) then
      raise exception 'Devolução conflitante';
    end if;
  end loop;
  select sum(centavos) into total from private.obrix_hml_pix_devolucoes where pagamento_id = p.id;
  if total > p.valor * 100 then raise exception 'Devolução excedente'; end if;
  if total = p.valor * 100 then
    perform public.obrix_hml_estado_efi_v1(p.id, p_empresa, p_txid, 'DEVOLVIDO');
    if not exists (select 1 from public.pagamentos_assinatura where id = p.id and status = 'reembolsado' and (aplicado_em is null or revertido_em is not null)) then
      raise exception 'Devolução integral sem confirmação do estado final';
    end if;
    return 'reembolsado';
  end if;
  return 'devolucao_parcial';
end $function$
;
ALTER FUNCTION public.obrix_hml_registrar_devolucoes_pix(p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_registrar_devolucoes_pix(p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_registrar_devolucoes_pix(p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_reservar_envio_cartao(p_solicitacao uuid, p_operador uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  s public.obrix_solicitacoes_assinatura%rowtype;
  p public.pagamentos_assinatura%rowtype;
begin
  if not exists (select 1 from obrix_admin_hml.operadores where user_id = p_operador) then
    raise exception 'Permissão negada' using errcode = '42501';
  end if;
  select * into strict s from public.obrix_solicitacoes_assinatura where id = p_solicitacao and tipo = 'reembolso' and status = 'em_analise' for update;
  select * into strict p from public.pagamentos_assinatura
  where id = s.pagamento_id and assinatura_id = s.assinatura_id and empresa_id = s.empresa_id
    and provedor = 'efi' and metodo = 'cartao' and status = 'aprovado'
    and revertido_em is null and aplicado_em is not null
    and not private.obrix_hml_eh_simulado(detalhes)
    and detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
  for update;
  -- Qualquer operador autorizado em obrix_admin_hml.operadores pode concluir o envio único se envio_em ainda for NULL (achado A3).
  update obrix_admin_hml.reservas_reembolso_cobrancas
  set envio_em = now(), envio_operador_id = p_operador
  where solicitacao_id = s.id and pagamento_id = p.id and metodo = 'cartao'
    and cobranca_id = p.provedor_pagamento_id and centavos = p.valor * 100
    and envio_em is null;
  return found;
end $function$
;
ALTER FUNCTION public.obrix_hml_reservar_envio_cartao(p_solicitacao uuid, p_operador uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_reservar_envio_cartao(p_solicitacao uuid, p_operador uuid) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_reservar_envio_cartao(p_solicitacao uuid, p_operador uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.obrix_hml_reverter_pagamento_assinatura(p_pagamento_id uuid, p_motivo text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT private.obrix_reverter_pagamento_assinatura_hml_ensaio(p_pagamento_id,p_motivo);
$function$
;
ALTER FUNCTION public.obrix_hml_reverter_pagamento_assinatura(p_pagamento_id uuid, p_motivo text) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.obrix_hml_reverter_pagamento_assinatura(p_pagamento_id uuid, p_motivo text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.obrix_hml_reverter_pagamento_assinatura(p_pagamento_id uuid, p_motivo text) TO service_role;

CREATE POLICY admin_decisoes_leitura ON obrix_admin_hml.decisoes AS PERMISSIVE FOR SELECT TO authenticated USING (( SELECT obrix_admin_hml.autorizado() AS autorizado));
CREATE POLICY assinatura_ver_empresa ON public.assinaturas AS PERMISSIVE FOR SELECT TO authenticated USING ((empresa_id = ( SELECT p.empresa_id
   FROM perfis p
  WHERE (p.id = ( SELECT auth.uid() AS uid)))));
CREATE POLICY empresa_ver_propria ON public.empresas AS PERMISSIVE FOR SELECT TO authenticated USING ((id = ( SELECT p.empresa_id
   FROM perfis p
  WHERE (p.id = ( SELECT auth.uid() AS uid)))));
CREATE POLICY obrix_solic_admin_leitura ON public.obrix_solicitacoes_assinatura AS PERMISSIVE FOR SELECT TO authenticated USING (( SELECT obrix_admin_hml.autorizado() AS autorizado));
CREATE POLICY obrix_solic_insercao ON public.obrix_solicitacoes_assinatura AS PERMISSIVE FOR INSERT TO authenticated WITH CHECK (((user_id = ( SELECT auth.uid() AS uid)) AND (EXISTS ( SELECT 1
   FROM perfis p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.papel = 'proprietario'::text) AND (p.empresa_id = obrix_solicitacoes_assinatura.empresa_id)))) AND (EXISTS ( SELECT 1
   FROM assinaturas a
  WHERE ((a.id = obrix_solicitacoes_assinatura.assinatura_id) AND (a.empresa_id = obrix_solicitacoes_assinatura.empresa_id) AND (a.plano = ANY (ARRAY['mensal'::text, 'anual'::text])) AND ((obrix_solicitacoes_assinatura.tipo = 'reembolso'::text) OR (a.status = 'ativo'::text))))) AND ((tipo = 'cancelamento'::text) OR ((tipo = 'reembolso'::text) AND (EXISTS ( SELECT 1
   FROM pagamentos_assinatura pg
  WHERE ((pg.id = obrix_solicitacoes_assinatura.pagamento_id) AND (pg.empresa_id = obrix_solicitacoes_assinatura.empresa_id) AND (pg.assinatura_id = obrix_solicitacoes_assinatura.assinatura_id) AND (pg.status = 'aprovado'::text) AND (pg.aplicado_em IS NOT NULL) AND (pg.revertido_em IS NULL))))))));
CREATE POLICY obrix_solic_leitura ON public.obrix_solicitacoes_assinatura AS PERMISSIVE FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM perfis p
  WHERE ((p.id = ( SELECT auth.uid() AS uid)) AND (p.papel = 'proprietario'::text) AND (p.empresa_id = obrix_solicitacoes_assinatura.empresa_id)))));
CREATE POLICY pagamentos_assinatura_ver_empresa ON public.pagamentos_assinatura AS PERMISSIVE FOR SELECT TO authenticated USING ((empresa_id = ( SELECT p.empresa_id
   FROM perfis p
  WHERE (p.id = ( SELECT auth.uid() AS uid)))));
CREATE POLICY perfil_atualizar_proprio ON public.perfis AS PERMISSIVE FOR UPDATE TO authenticated USING ((id = ( SELECT auth.uid() AS uid))) WITH CHECK ((id = ( SELECT auth.uid() AS uid)));
CREATE POLICY perfil_ver_proprio ON public.perfis AS PERMISSIVE FOR SELECT TO authenticated USING ((id = ( SELECT auth.uid() AS uid)));
CREATE POLICY planos_assinatura_leitura ON public.planos_assinatura AS PERMISSIVE FOR SELECT TO authenticated USING ((ativo = true));
CREATE TRIGGER obrix_hml_cancelamento_ja_programado BEFORE INSERT ON public.obrix_solicitacoes_assinatura FOR EACH ROW WHEN ((new.tipo = 'cancelamento'::text)) EXECUTE FUNCTION obrix_admin_hml.bloquear_cancelamento_repetido();
CREATE TRIGGER obrix_hml_validar_emissao_bloco1 BEFORE INSERT ON public.pagamentos_assinatura FOR EACH ROW WHEN (((new.provedor = 'efi'::text) AND (new.status = ANY (ARRAY['criado'::text, 'pendente'::text, 'processando'::text])) AND (new.detalhes @> '{"serie": "bloco1-hml-v1", "homologacao_teste": true}'::jsonb))) EXECUTE FUNCTION private.obrix_hml_validar_emissao_bloco1();
COMMIT;
