-- Conferência das definições que serão substituídas. Uma edição remota concorrente interrompe a migração.
do $precondicao$
declare divergente text;
begin
  select e.nome into divergente from (values
    ('private.obrix_hml_eh_simulado', null, '9b88ff700fe6223aec21c88d8a7a4dee'),
    ('private.obrix_hml_recalcular_apos_reversao', '1192dd006ec9d81254f6cda10f6464e3', '1d8ea19673bbc6a25c78d0f14c397458'),
    ('public.obrix_hml_liquidar_v1', '7f1be1ed8b369143f1a6e1418ad00824', '4ee802e63cbd3ca37da603571f3a7100'),
    ('public.obrix_hml_estado_efi_v1', '85bb21a5a8c937dc4aa4fcb8c7c96335', '94b53bf5a086241f0a7a3f21b6c920e7'),
    ('public.obrix_hml_registrar_devolucoes_pix', '3fb3b0d4cbfd3ada961d20c6bc224f21', 'c5ec3a54fe142046027278696366539c'),
    ('obrix_admin_hml.encerrar_cancelamentos_vencidos', '732bdcb1bb981a6f7b1475cea2af3efb', '1ec1ef77d59d79735fe54a9f5d6d2a5c'),
    ('public.obrix_hml_preparar_reembolso_cobranca', 'cf0ca7902094ebe4e36a78c87e9a94e0', '95c445e9fc928c865b2edefcd35c9a64'),
    ('public.obrix_hml_reservar_envio_cartao', 'cb7dc6e244e5f7737fc1a53a18f7bb76', '22cade4b47eee99c5eee8da9964c03f1'),
    ('obrix_admin_hml.concluir_solicitacoes_cartao', null, 'dd29ff9ffaf7db3469107238f91cf206'),
    ('obrix_admin_hml.preparar_pix', '514be37346c1e310e82b8f205a0c0e3e', 'da0c797b3d27b291390c7f9240931307'),
    ('obrix_admin_hml.concluir_solicitacoes_pix', '08ec71b3a9c8b59ae10ac6f1e80b5b1f', '4f437d4183b20e46d1ffe08df1c61939'),
    ('public.obrix_hml_pix_conciliar_multiplas', null, 'fd94b1f2a09e4a5291133a19f701080d')
  ) e(nome, antes, depois)
  left join (select n.nspname || '.' || p.proname as nome, md5(p.prosrc) as corpo
             from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace) a using(nome)
  where a.corpo is distinct from e.antes and a.corpo is distinct from e.depois limit 1;
  if found then raise exception 'Definição HML mudou desde a revisão: %', divergente; end if;
end $precondicao$;

-- OBRIX HML — Consolidação técnica dos achados da Auditoria Independente dos Blocos 1 e 2 (05/12/2026).
-- Aplicar SOMENTE no projeto de homologação isolado xavwkfgrnowmusbkbiea. NUNCA aplicar em produção.

-- 1. Padronização da detecção de pagamento simulado (achado M2).
create or replace function private.obrix_hml_eh_simulado(p_detalhes jsonb)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(p_detalhes ? 'simulado', false)
     and (p_detalhes->'simulado') is distinct from 'false'::jsonb
$$;
revoke all on function private.obrix_hml_eh_simulado(jsonb) from public, anon, authenticated;

-- 2. Preservação de períodos pagos futuros contíguos ao trial vigente em reversões (achado A1),
--    preservando assinaturas permanentes, cancelamentos programados e bloqueio contra antecipação com lacuna.
create or replace function private.obrix_hml_recalcular_apos_reversao(p public.pagamentos_assinatura)
returns void
language plpgsql
set search_path = ''
as $$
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
end $$;
revoke all on function private.obrix_hml_recalcular_apos_reversao(public.pagamentos_assinatura) from public, anon, authenticated;

-- 3. Padronização de obrix_hml_liquidar_v1, obrix_hml_estado_efi_v1 e obrix_hml_registrar_devolucoes_pix (M2 + A5 B1).
create or replace function public.obrix_hml_liquidar_v1(
  p_id uuid, p_empresa uuid, p_origem text, p_cobranca text, p_referencia text,
  p_centavos integer, p_moeda text, p_status text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function public.obrix_hml_liquidar_v1(uuid, uuid, text, text, text, integer, text, text) from public, anon, authenticated;
grant execute on function public.obrix_hml_liquidar_v1(uuid, uuid, text, text, text, integer, text, text) to service_role;

create or replace function public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function public.obrix_hml_estado_efi_v1(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.obrix_hml_estado_efi_v1(uuid, uuid, text, text) to service_role;

create or replace function public.obrix_hml_registrar_devolucoes_pix(
  p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function public.obrix_hml_registrar_devolucoes_pix(uuid, uuid, text, text, jsonb) from public, anon, authenticated;
grant execute on function public.obrix_hml_registrar_devolucoes_pix(uuid, uuid, text, text, jsonb) to service_role;

-- 4. Registro deduplicado de pendências quando cancelamento vencido encontra pagamento legado sem janela (achado M3).
create table if not exists obrix_admin_hml.pendencias_conciliacao (
  id uuid primary key default gen_random_uuid(),
  assinatura_id uuid not null references public.assinaturas(id),
  motivo text not null,
  referencia_fim timestamptz not null,
  criado_em timestamptz not null default now(),
  resolvido_em timestamptz,
  unique (assinatura_id, motivo, referencia_fim)
);
revoke all on obrix_admin_hml.pendencias_conciliacao from public, anon, authenticated;

create or replace function obrix_admin_hml.encerrar_cancelamentos_vencidos()
returns integer
language plpgsql
set search_path = ''
as $$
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
end $$;
revoke all on function obrix_admin_hml.encerrar_cancelamentos_vencidos() from public, anon, authenticated;

-- 5. Correção multi-operador em obrix_hml_reservar_envio_cartao (achado A3) e preparação unificada (M2).
alter table obrix_admin_hml.reservas_reembolso_cobrancas add column if not exists envio_operador_id uuid;

create or replace function public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function public.obrix_hml_preparar_reembolso_cobranca(uuid) from public, anon;
grant execute on function public.obrix_hml_preparar_reembolso_cobranca(uuid) to authenticated;

create or replace function public.obrix_hml_reservar_envio_cartao(p_solicitacao uuid, p_operador uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function public.obrix_hml_reservar_envio_cartao(uuid, uuid) from public, anon, authenticated;
grant execute on function public.obrix_hml_reservar_envio_cartao(uuid, uuid) to service_role;

-- 6. Encerramento automático das solicitações de estorno de cartão após confirmação na Efí (achado A2).
create or replace function obrix_admin_hml.concluir_solicitacoes_cartao()
returns integer
language plpgsql
set search_path = ''
as $$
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
end $$;
revoke all on function obrix_admin_hml.concluir_solicitacoes_cartao() from public, anon, authenticated;

do $$
declare existing_jobid bigint;
begin
  for existing_jobid in select jobid from cron.job where jobname = 'obrix-hml-concluir-solicitacoes-cartao' loop
    perform cron.unschedule(existing_jobid);
  end loop;
  perform cron.schedule('obrix-hml-concluir-solicitacoes-cartao', '* * * * *', 'select obrix_admin_hml.concluir_solicitacoes_cartao()');
end $$;

-- 7. Padronização em preparar_pix e concluir_solicitacoes_pix (M2) + conciliação administrativa assistida para Pix em múltiplas parciais (A4).
create or replace function obrix_admin_hml.preparar_pix(p_id uuid)
returns table(devolucao_id text, e2eid text, valor numeric)
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function obrix_admin_hml.preparar_pix(uuid) from public, anon, authenticated;
-- A RPC pública é SECURITY INVOKER. O auxiliar mantém a autorização interna por auth.uid().
grant execute on function obrix_admin_hml.preparar_pix(uuid) to authenticated;

create or replace function obrix_admin_hml.concluir_solicitacoes_pix()
returns integer
language plpgsql
set search_path = ''
as $$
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
end $$;
revoke all on function obrix_admin_hml.concluir_solicitacoes_pix() from public, anon, authenticated;

-- Conclusão administrativa assistida quando a devolução integral Pix ocorreu por múltiplas parciais confirmadas pela Efí (achado A4).
create or replace function public.obrix_hml_pix_conciliar_multiplas(p_id uuid, p_justificativa text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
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
end $$;
revoke all on function public.obrix_hml_pix_conciliar_multiplas(uuid, text) from public, anon;
grant execute on function public.obrix_hml_pix_conciliar_multiplas(uuid, text) to authenticated;
