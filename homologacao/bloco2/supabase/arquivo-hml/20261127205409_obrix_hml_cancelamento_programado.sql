create table obrix_admin_hml.cancelamentos_programados (
solicitacao_id uuid primary key references public.obrix_solicitacoes_assinatura(id),
assinatura_id uuid not null references public.assinaturas(id),
operador_id uuid not null,
registrado_em timestamptz not null default now(),
acesso_ate timestamptz not null,
justificativa text not null check(char_length(justificativa) between 10 and 2000)
);
alter table obrix_admin_hml.cancelamentos_programados enable row level security;
revoke all on obrix_admin_hml.cancelamentos_programados from public,anon,authenticated;
create function obrix_admin_hml.programar_cancelamento(p_id uuid,p_justificativa text) returns jsonb language plpgsql security definer set search_path='' as $$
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
end $$;
revoke all on function obrix_admin_hml.programar_cancelamento(uuid,text) from public,anon,authenticated;
grant execute on function obrix_admin_hml.programar_cancelamento(uuid,text) to authenticated;
create function public.obrix_hml_programar_cancelamento(p_id uuid,p_justificativa text) returns jsonb language sql security invoker set search_path='' as $$select obrix_admin_hml.programar_cancelamento(p_id,p_justificativa)$$;
revoke all on function public.obrix_hml_programar_cancelamento(uuid,text) from public,anon,authenticated;
grant execute on function public.obrix_hml_programar_cancelamento(uuid,text) to authenticated;
