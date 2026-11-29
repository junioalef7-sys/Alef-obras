create table private.obrix_hml_pix_devolucoes (
 pagamento_id uuid not null references public.pagamentos_assinatura(id),
 devolucao_id text not null check (devolucao_id ~ '^[A-Za-z0-9]{1,35}$'),
 e2eid text not null check (e2eid ~ '^E[A-Za-z0-9]{31}$'),
 centavos integer not null check (centavos>0),
 registrado_em timestamptz not null default now(),
 primary key(pagamento_id,devolucao_id), unique(e2eid,devolucao_id)
);
revoke all on private.obrix_hml_pix_devolucoes from public,anon,authenticated;
create function private.obrix_hml_recalcular_apos_reversao(p public.pagamentos_assinatura) returns void
language plpgsql set search_path='' as $$
declare a public.assinaturas%rowtype; vigente tstzrange; plano_atual text; limite timestamptz;
begin
 select * into strict a from public.assinaturas where id=p.assinatura_id and empresa_id=p.empresa_id for update;
 if not exists(select 1 from private.obrix_hml_liquidacoes_v1 where pagamento_id=p.id) then raise exception 'Liquidação ausente'; end if;
 update public.pagamentos_assinatura set revertido_em=now() where id=p.id and revertido_em is null;
 if a.plano='permanente' then return; end if;
 if exists(select 1 from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null and (x.periodo_concedido_inicio is null or x.periodo_concedido_fim is null or x.periodo_concedido_inicio>=x.periodo_concedido_fim)) then raise exception 'Período legado exige conciliação'; end if;
 select r into vigente from unnest((select range_agg(tstzrange(x.periodo_concedido_inicio,x.periodo_concedido_fim,'[)')) from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null)) r where r @> now();
 select c.acesso_ate into limite from obrix_admin_hml.cancelamentos_programados c where c.assinatura_id=a.id and not exists(select 1 from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.aplicado_em>c.registrado_em and x.revertido_em is null and x.status='aprovado') order by c.registrado_em desc limit 1;
 if vigente is not null and (limite is null or limite>now()) then
 select x.plano into strict plano_atual from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.revertido_em is null and x.status='aprovado' and x.aplicado_em is not null and x.periodo_concedido_inicio<=now() and x.periodo_concedido_fim>now() order by x.periodo_concedido_inicio desc,x.id limit 1;
 update public.assinaturas set plano=plano_atual,status='ativo',periodo_inicio=lower(vigente),periodo_fim=least(upper(vigente),limite),atualizado_em=now() where id=a.id;
 elsif a.trial_fim>now() and (limite is null or limite>now()) then
 update public.assinaturas set plano='teste',status='teste',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=now() where id=a.id;
 else
 update public.assinaturas set status='cancelado',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=now() where id=a.id;
 end if;
end $$;
revoke all on function private.obrix_hml_recalcular_apos_reversao(public.pagamentos_assinatura) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare p public.pagamentos_assinatura%rowtype; novo text;
begin
 select * into strict p from public.pagamentos_assinatura where id=p_id and empresa_id=p_empresa for update;
 if p.provedor is distinct from 'efi' or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or
    p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or p_cobranca is null or
    p_cobranca is distinct from (case when p.metodo='pix' then p.provedor_preferencia_id else p.provedor_pagamento_id end) then
    raise exception 'Cobrança fora do escopo'; end if;
 novo:=case lower(trim(p_estado)) when 'refunded' then 'reembolsado' when 'devolvido' then 'reembolsado'
   when 'contested' then 'estornado' when 'canceled' then 'cancelado' when 'removida_pelo_usuario_recebedor' then 'cancelado'
   when 'removida_pelo_psp' then 'cancelado' when 'expired' then 'expirado' when 'unpaid' then 'rejeitado'
   when 'approved' then 'processando' when 'identified' then 'processando' when 'settled' then 'pendente'
   when 'waiting' then 'pendente' when 'ativa' then 'pendente' when 'link' then 'pendente' when 'new' then 'pendente' end;
 if p.detalhes ? 'simulado' then raise exception 'Ensaio simulado'; end if;
 if p.metodo='pix' and novo='reembolsado' and (select coalesce(sum(centavos),0) from private.obrix_hml_pix_devolucoes where pagamento_id=p.id) is distinct from p.valor*100 then raise exception 'Devolução integral não comprovada'; end if;
 if p.metodo='pix' and p.aplicado_em is not null and novo in ('estornado','cancelado') then raise exception 'Reversão Pix exige devolução confirmada'; end if;
 if novo is null then raise exception 'Estado desconhecido'; end if;
 if p.revertido_em is not null or p.status in ('reembolsado','estornado','cancelado') then return; end if;
 if p.aplicado_em is not null then
   if novo not in ('reembolsado','estornado','cancelado') then return; end if;
   perform private.obrix_hml_recalcular_apos_reversao(p);
 end if;
 update public.pagamentos_assinatura set status=novo,atualizado_em=now() where id=p_id and status is distinct from novo;
end;
$function$
;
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
  select * into strict pag from public.pagamentos_assinatura where id=p_id and empresa_id=p_empresa for update;
  if pag.provedor is distinct from 'efi' or pag.detalhes->>'serie' is distinct from 'bloco1-hml-v1'
     or pag.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or pag.detalhes ? 'simulado'
     or p_moeda is distinct from 'BRL' or pag.moeda is distinct from 'BRL'
     or p_referencia is null or length(trim(p_referencia)) not between 1 and 128 then
    raise exception 'Origem ou moeda inválida';
  end if;
  if pag.metodo='pix' and exists(select 1 from private.obrix_hml_pix_devolucoes where pagamento_id=pag.id) then raise exception 'Pix com devolução já registrada'; end if;
  if pag.metodo='pix' then
    if p_origem is distinct from 'pix-h' or p_status is distinct from 'CONCLUIDA' or
       p_cobranca is distinct from pag.provedor_preferencia_id or p_cobranca is null or
       p_referencia !~ '^E[0-9A-Za-z]{31}$' then raise exception 'Pix sem comprovação integral'; end if;
  elsif pag.metodo in ('cartao','boleto') then
    if p_origem is distinct from 'cobrancas-h' or p_status is distinct from 'paid' or
       p_cobranca is distinct from pag.provedor_pagamento_id or p_referencia is distinct from p_cobranca then
      raise exception 'Cobrança sem liquidação financeira';
    end if;
  else raise exception 'Método inválido'; end if;
  select valor into strict preco from public.planos_assinatura where codigo=pag.plano and ativo for share;
  if p_centavos is distinct from (case pag.plano when 'mensal' then 3990 when 'anual' then 39900 else -1 end)
     or preco*100 is distinct from p_centavos::numeric or pag.valor is distinct from preco then
     raise exception 'Valor divergente'; end if;
  if pag.revertido_em is not null or pag.status in ('reembolsado','estornado','cancelado') then
    raise exception 'Pagamento encerrado'; end if;
  select * into anterior from private.obrix_hml_liquidacoes_v1 where pagamento_id=p_id;
  if found then
    if anterior.referencia is distinct from p_referencia or anterior.origem is distinct from p_origem then
      raise exception 'Referência divergente'; end if;
    return jsonb_build_object('aplicado',true,'duplicado',true);
  end if;
  if pag.aplicado_em is not null then raise exception 'Pagamento já aplicado por outro fluxo'; end if;
  select * into strict ass from public.assinaturas where id=pag.assinatura_id and empresa_id=p_empresa for update;
  insert into private.obrix_hml_liquidacoes_v1(pagamento_id,origem,referencia,valor_centavos)
    values(p_id,p_origem,p_referencia,p_centavos);
  if ass.plano is distinct from 'permanente' then
    inicio:=greatest(now(),case when ass.status='ativo' then ass.periodo_fim when ass.status='teste' then ass.trial_fim end);
    fim:=inicio+case when pag.plano='anual' then interval '1 year' else interval '1 month' end;
    update public.assinaturas set plano=pag.plano,status='ativo',
      periodo_inicio=case when ass.status='ativo' and ass.periodo_fim>now() then coalesce(ass.periodo_inicio,inicio) else inicio end,
      periodo_fim=fim,provedor_pagamento='efi',atualizado_em=now() where id=ass.id;
  end if;
  update public.pagamentos_assinatura set status='aprovado',aprovado_em=now(),aplicado_em=now(),
    periodo_concedido_inicio=inicio,periodo_concedido_fim=fim,atualizado_em=now() where id=p_id;
  return jsonb_build_object('aplicado',true,'duplicado',false,'periodo_fim',fim);
end;
$function$
;
create function public.obrix_hml_registrar_devolucoes_pix(p_id uuid,p_empresa uuid,p_txid text,p_e2eid text,p_devolucoes jsonb) returns text language plpgsql security definer set search_path='' as $$
declare p public.pagamentos_assinatura%rowtype; d jsonb; valor integer; total bigint; ref text;
begin
 select * into strict p from public.pagamentos_assinatura where id=p_id and empresa_id=p_empresa for update;
 if p.metodo is distinct from 'pix' or p.provedor is distinct from 'efi' or p.moeda is distinct from 'BRL' or p.valor<=0 or p.provedor_preferencia_id is distinct from p_txid or p_txid is null or p_e2eid is null or p_e2eid !~ '^E[A-Za-z0-9]{31}$' or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or p.detalhes ? 'simulado' then raise exception 'Origem de devolução inválida'; end if;
 if exists(select 1 from private.obrix_hml_liquidacoes_v1 where pagamento_id=p.id and (referencia<>p_e2eid or origem<>'pix-h' or valor_centavos<>p.valor*100)) or exists(select 1 from private.obrix_hml_pix_devolucoes where pagamento_id=p.id and e2eid<>p_e2eid) then raise exception 'Recebimento divergente'; end if;
 if jsonb_typeof(p_devolucoes) is distinct from 'array' or jsonb_array_length(p_devolucoes)=0 then raise exception 'Devoluções ausentes'; end if;
 for d in select value from jsonb_array_elements(p_devolucoes) loop
 if d->>'status' is distinct from 'DEVOLVIDO' or coalesce(d->>'centavos','') !~ '^[1-9][0-9]{0,8}$' then raise exception 'Devolução inválida'; end if;
 valor:=(d->>'centavos')::integer; ref:=d->>'id';
 insert into private.obrix_hml_pix_devolucoes(pagamento_id,devolucao_id,e2eid,centavos) values(p.id,ref,p_e2eid,valor) on conflict(pagamento_id,devolucao_id) do nothing;
 if not exists(select 1 from private.obrix_hml_pix_devolucoes where pagamento_id=p.id and devolucao_id=ref and centavos=valor and e2eid=p_e2eid) then raise exception 'Devolução conflitante'; end if;
 end loop;
 select sum(centavos) into total from private.obrix_hml_pix_devolucoes where pagamento_id=p.id;
 if total>p.valor*100 then raise exception 'Devolução excedente'; end if;
 if total=p.valor*100 then perform public.obrix_hml_estado_efi_v1(p.id,p_empresa,p_txid,'DEVOLVIDO'); return 'reembolsado'; end if;
 return 'devolucao_parcial';
end $$;
revoke all on function public.obrix_hml_registrar_devolucoes_pix(uuid,uuid,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.obrix_hml_registrar_devolucoes_pix(uuid,uuid,text,text,jsonb) to service_role;