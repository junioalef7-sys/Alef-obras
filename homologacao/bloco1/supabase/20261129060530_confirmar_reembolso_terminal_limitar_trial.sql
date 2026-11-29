do $guard$ begin
if (select pg_get_functiondef(oid) from pg_proc where proname='obrix_hml_estado_efi_v1') is distinct from $orig$CREATE OR REPLACE FUNCTION public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text)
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
$orig$ then raise exception 'Definição alterada: obrix_hml_estado_efi_v1'; end if;
if (select pg_get_functiondef(oid) from pg_proc where proname='obrix_hml_recalcular_apos_reversao') is distinct from $orig$CREATE OR REPLACE FUNCTION private.obrix_hml_recalcular_apos_reversao(p pagamentos_assinatura)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
end $function$
$orig$ then raise exception 'Definição alterada: obrix_hml_recalcular_apos_reversao'; end if;
if (select pg_get_functiondef(oid) from pg_proc where proname='obrix_hml_registrar_devolucoes_pix') is distinct from $orig$CREATE OR REPLACE FUNCTION public.obrix_hml_registrar_devolucoes_pix(p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end $function$
$orig$ then raise exception 'Definição alterada: obrix_hml_registrar_devolucoes_pix'; end if;
end $guard$;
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
 -- A soma integral do Pix já foi validada contra o histórico confirmado.
 if p.metodo='pix' and novo='reembolsado' then
   if p.aplicado_em is not null and p.revertido_em is null then
     perform private.obrix_hml_recalcular_apos_reversao(p);
   end if;
   update public.pagamentos_assinatura set status=novo,atualizado_em=now()
   where id=p.id and status is distinct from novo;
   return;
 end if;
 if p.revertido_em is not null or p.status in ('reembolsado','estornado','cancelado') then return; end if;
 if p.aplicado_em is not null then
   if novo not in ('reembolsado','estornado','cancelado') then return; end if;
   perform private.obrix_hml_recalcular_apos_reversao(p);
 end if;
 update public.pagamentos_assinatura set status=novo,atualizado_em=now() where id=p_id and status is distinct from novo;
end;
$function$
;
CREATE OR REPLACE FUNCTION private.obrix_hml_recalcular_apos_reversao(p pagamentos_assinatura)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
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
 update public.assinaturas set plano='teste',status='teste',trial_fim=least(a.trial_fim,limite),periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=now() where id=a.id;
 else
 update public.assinaturas set status='cancelado',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=now() where id=a.id;
 end if;
end $function$
;
CREATE OR REPLACE FUNCTION public.obrix_hml_registrar_devolucoes_pix(p_id uuid, p_empresa uuid, p_txid text, p_e2eid text, p_devolucoes jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 if total=p.valor*100 then
   perform public.obrix_hml_estado_efi_v1(p.id,p_empresa,p_txid,'DEVOLVIDO');
   if not exists(select 1 from public.pagamentos_assinatura where id=p.id and status='reembolsado' and (aplicado_em is null or revertido_em is not null)) then
     raise exception 'Devolução integral sem confirmação do estado final';
   end if;
   return 'reembolsado';
 end if;
 return 'devolucao_parcial';
end $function$
;;
