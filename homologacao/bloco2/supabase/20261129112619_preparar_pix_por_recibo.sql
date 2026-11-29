do $guard$ begin if pg_get_functiondef('obrix_admin_hml.preparar_pix(uuid)'::regprocedure) is distinct from $before$CREATE OR REPLACE FUNCTION obrix_admin_hml.preparar_pix(p_id uuid)
 RETURNS TABLE(devolucao_id text, e2eid text, valor numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.obrix_solicitacoes_assinatura%rowtype; pg public.pagamentos_assinatura%rowtype; v numeric; existing obrix_admin_hml.devolucoes_pix%rowtype;
begin
if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
select * into s from public.obrix_solicitacoes_assinatura where id=p_id for update;
if s.id is null or s.tipo<>'reembolso' or s.status<>'em_analise' then raise exception 'Solicitação não está em análise'; end if;
select * into pg from public.pagamentos_assinatura where id=s.pagamento_id and empresa_id=s.empresa_id and assinatura_id=s.assinatura_id for update;
if pg.id is null or pg.provedor<>'efi' or pg.metodo<>'pix' or pg.status<>'aprovado' or pg.revertido_em is not null or pg.aplicado_em is null or pg.detalhes->>'homologacao_teste' is distinct from 'true' or coalesce(pg.provedor_pagamento_id,'') !~ '^E[A-Za-z0-9]{31}$' then raise exception 'Pagamento Pix Efí de homologação não elegível'; end if;
if lower(coalesce(pg.detalhes->>'simulado','false')) in ('true','1','sim','yes') then raise exception 'Pagamento simulado não elegível para devolução'; end if;
if coalesce(pg.detalhes->>'efi_valor_cobrado','') !~ '^[0-9]+([.][0-9]{1,2})?$' then raise exception 'Valor Efí não confirmado'; end if;
v=(pg.detalhes->>'efi_valor_cobrado')::numeric;
if v<=0 or v>pg.valor then raise exception 'Valor incompatível'; end if;
select * into existing from obrix_admin_hml.devolucoes_pix d where d.pagamento_id=pg.id;
if existing.solicitacao_id is not null and existing.solicitacao_id<>s.id then raise exception 'Pagamento já reservado para devolução'; end if;
if existing.solicitacao_id is null then
insert into obrix_admin_hml.devolucoes_pix(solicitacao_id,pagamento_id,devolucao_id,e2eid,valor,operador_id) values(s.id,pg.id,replace(s.id::text,'-',''),pg.provedor_pagamento_id,v,auth.uid());
end if;
return query select d.devolucao_id,d.e2eid,d.valor from obrix_admin_hml.devolucoes_pix d where d.solicitacao_id=s.id;
end $function$
$before$ then raise exception 'Definição remota alterada'; end if; end $guard$;
CREATE OR REPLACE FUNCTION obrix_admin_hml.preparar_pix(p_id uuid)
 RETURNS TABLE(devolucao_id text, e2eid text, valor numeric)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare s public.obrix_solicitacoes_assinatura%rowtype; pg public.pagamentos_assinatura%rowtype; v numeric; recibo text; l private.obrix_hml_liquidacoes_v1%rowtype; existing obrix_admin_hml.devolucoes_pix%rowtype;
begin
if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
select * into s from public.obrix_solicitacoes_assinatura where id=p_id for update;
if s.id is null or s.tipo<>'reembolso' or s.status<>'em_analise' then raise exception 'Solicitação não está em análise'; end if;
select * into pg from public.pagamentos_assinatura where id=s.pagamento_id and empresa_id=s.empresa_id and assinatura_id=s.assinatura_id for update;
if pg.id is null or pg.provedor<>'efi' or pg.metodo<>'pix' or pg.status<>'aprovado' or pg.revertido_em is not null or pg.aplicado_em is null or pg.detalhes->>'homologacao_teste' is distinct from 'true' then raise exception 'Pagamento Pix Efí de homologação não elegível'; end if;
if lower(coalesce(pg.detalhes->>'simulado','false')) in ('true','1','sim','yes') then raise exception 'Pagamento simulado não elegível para devolução'; end if;
select * into l from private.obrix_hml_liquidacoes_v1 where pagamento_id=pg.id;
if found then
 if l.origem<>'pix-h' or l.valor_centavos<>pg.valor*100 or l.referencia !~ '^E[A-Za-z0-9]{31}$' or pg.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or pg.moeda is distinct from 'BRL' then raise exception 'Recibo Pix incompatível'; end if;
 recibo:=l.referencia;
 v:=l.valor_centavos/100.0;
else
 recibo:=pg.provedor_pagamento_id;
 if coalesce(recibo,'') !~ '^E[A-Za-z0-9]{31}$' then raise exception 'Recibo Pix ausente'; end if;
 if coalesce(pg.detalhes->>'efi_valor_cobrado','') !~ '^[0-9]+([.][0-9]{1,2})?$' then raise exception 'Valor Efí não confirmado'; end if;
v=(pg.detalhes->>'efi_valor_cobrado')::numeric;
end if;
if v<=0 or v>pg.valor then raise exception 'Valor incompatível'; end if;
select * into existing from obrix_admin_hml.devolucoes_pix d where d.pagamento_id=pg.id;
if existing.solicitacao_id is not null and existing.solicitacao_id<>s.id then raise exception 'Pagamento já reservado para devolução'; end if;
if existing.solicitacao_id is null then
insert into obrix_admin_hml.devolucoes_pix(solicitacao_id,pagamento_id,devolucao_id,e2eid,valor,operador_id) values(s.id,pg.id,replace(s.id::text,'-',''),recibo,v,auth.uid());
end if;
return query select d.devolucao_id,d.e2eid,d.valor from obrix_admin_hml.devolucoes_pix d where d.solicitacao_id=s.id;
end $function$
;