alter table obrix_admin_hml.reservas_reembolso_cobrancas add column envio_em timestamptz;
create function public.obrix_hml_reservar_envio_cartao(p_solicitacao uuid,p_operador uuid) returns boolean language plpgsql security definer set search_path='' as $$
declare s public.obrix_solicitacoes_assinatura%rowtype; p public.pagamentos_assinatura%rowtype;
begin
 if not exists(select 1 from obrix_admin_hml.operadores where user_id=p_operador) then raise exception 'Permissão negada' using errcode='42501'; end if;
 select * into strict s from public.obrix_solicitacoes_assinatura where id=p_solicitacao and tipo='reembolso' and status='em_analise' for update;
 select * into strict p from public.pagamentos_assinatura where id=s.pagamento_id and assinatura_id=s.assinatura_id and empresa_id=s.empresa_id and provedor='efi' and metodo='cartao' and status='aprovado' and revertido_em is null and aplicado_em is not null and not (detalhes ? 'simulado') and detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}' for update;
 update obrix_admin_hml.reservas_reembolso_cobrancas set envio_em=now() where solicitacao_id=s.id and pagamento_id=p.id and operador_id=p_operador and metodo='cartao' and cobranca_id=p.provedor_pagamento_id and centavos=p.valor*100 and envio_em is null;
 return found;
end $$;
revoke all on function public.obrix_hml_reservar_envio_cartao(uuid,uuid) from public,anon,authenticated;
grant execute on function public.obrix_hml_reservar_envio_cartao(uuid,uuid) to service_role;