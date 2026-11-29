create function obrix_admin_hml.encerrar_cancelamentos_vencidos() returns integer
language plpgsql set search_path='' as $$
declare a public.assinaturas%rowtype; total integer:=0;
begin
 for a in select x.* from public.assinaturas x
 where x.status='ativo' and x.plano in ('mensal','anual')
 and x.provedor_assinatura_id is null and x.periodo_fim<=now()
 and exists(select 1 from obrix_admin_hml.cancelamentos_programados c where c.assinatura_id=x.id and c.acesso_ate=x.periodo_fim)
 order by x.periodo_fim,x.id limit 100 for update of x skip locked
 loop
   if exists(select 1 from public.pagamentos_assinatura p where p.empresa_id=a.empresa_id and p.assinatura_id=a.id and p.status='aprovado' and p.aplicado_em is not null and p.revertido_em is null and (p.periodo_concedido_fim is null or p.periodo_concedido_fim>now())) then continue; end if;
   update public.assinaturas set status='cancelado',atualizado_em=now() where id=a.id;
   total:=total+1;
 end loop;
 return total;
end $$;
revoke all on function obrix_admin_hml.encerrar_cancelamentos_vencidos() from public,anon,authenticated;
select cron.schedule('obrix-hml-encerrar-cancelamentos','* * * * *','select obrix_admin_hml.encerrar_cancelamentos_vencidos()');

create table obrix_admin_hml.reservas_reembolso_cobrancas (
 pagamento_id uuid primary key references public.pagamentos_assinatura(id),
 solicitacao_id uuid not null unique references public.obrix_solicitacoes_assinatura(id),
 operador_id uuid not null, criado_em timestamptz not null default now(),
 metodo text not null check(metodo in ('boleto','cartao')),
 centavos integer not null check(centavos>0),
 cobranca_id text not null unique
);
revoke all on obrix_admin_hml.reservas_reembolso_cobrancas from public,anon,authenticated;
create function public.obrix_hml_preparar_reembolso_cobranca(p_solicitacao uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s public.obrix_solicitacoes_assinatura%rowtype; p public.pagamentos_assinatura%rowtype;
 r obrix_admin_hml.reservas_reembolso_cobrancas%rowtype; l private.obrix_hml_liquidacoes_v1%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict s from public.obrix_solicitacoes_assinatura where id=p_solicitacao for update;
 if s.tipo<>'reembolso' or s.status<>'em_analise' then raise exception 'Solicitação incompatível'; end if;
 select * into strict p from public.pagamentos_assinatura where id=s.pagamento_id and empresa_id=s.empresa_id and assinatura_id=s.assinatura_id for update;
 if p.provedor is distinct from 'efi' or p.metodo not in ('boleto','cartao') or p.status is distinct from 'aprovado' or p.aplicado_em is null or p.revertido_em is not null or p.detalhes ? 'simulado' or p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or p.moeda is distinct from 'BRL' then raise exception 'Pagamento inelegível'; end if;
 select * into l from private.obrix_hml_liquidacoes_v1 where pagamento_id=p.id and origem='cobrancas-h' and referencia=p.provedor_pagamento_id and valor_centavos=p.valor*100;
 if l.pagamento_id is null then raise exception 'Liquidação integral ausente'; end if;
 insert into obrix_admin_hml.reservas_reembolso_cobrancas(pagamento_id,solicitacao_id,operador_id,metodo,centavos,cobranca_id) values(p.id,s.id,auth.uid(),p.metodo,l.valor_centavos,l.referencia)
 on conflict(pagamento_id) do nothing;
 select * into strict r from obrix_admin_hml.reservas_reembolso_cobrancas where pagamento_id=p.id;
 if r.solicitacao_id<>s.id then raise exception 'Pagamento reservado em outra solicitação'; end if;
 return jsonb_build_object('solicitacao',s.id,'procedimento',case p.metodo when 'cartao' then 'estorno_cartao_efi' else 'devolucao_acordada_com_cliente' end,'centavos',r.centavos,'cobranca_id',r.cobranca_id,'estado','reservado');
end $$;
revoke all on function public.obrix_hml_preparar_reembolso_cobranca(uuid) from public,anon;
grant execute on function public.obrix_hml_preparar_reembolso_cobranca(uuid) to authenticated;