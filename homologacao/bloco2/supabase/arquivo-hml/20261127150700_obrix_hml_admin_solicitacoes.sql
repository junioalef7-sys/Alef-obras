create schema if not exists obrix_admin_hml;
revoke all on schema obrix_admin_hml from public,anon,authenticated;
create table obrix_admin_hml.operadores(user_id uuid primary key references auth.users(id) on delete cascade);
create table obrix_admin_hml.decisoes(id uuid primary key default gen_random_uuid(), solicitacao_id uuid not null references public.obrix_solicitacoes_assinatura(id), operador_id uuid not null, anterior text not null, novo text not null, justificativa text not null, criado_em timestamptz not null default now());
revoke all on all tables in schema obrix_admin_hml from public,anon,authenticated;
alter table obrix_admin_hml.operadores enable row level security;
alter table obrix_admin_hml.decisoes enable row level security;
grant usage on schema obrix_admin_hml to authenticated;
create function obrix_admin_hml.autorizado() returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from obrix_admin_hml.operadores where user_id=auth.uid())$$;
revoke all on function obrix_admin_hml.autorizado() from public,anon;
grant execute on function obrix_admin_hml.autorizado() to authenticated;
create policy obrix_solic_admin_leitura on public.obrix_solicitacoes_assinatura for select to authenticated using ((select obrix_admin_hml.autorizado()));
create function obrix_admin_hml.decidir(p_id uuid,p_status text,p_justificativa text) returns void language plpgsql security definer set search_path='' as $$
declare antigo text;
begin
if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
if p_status is null or p_status not in ('em_analise','indeferida') or p_justificativa is null or char_length(trim(p_justificativa)) not between 10 and 2000 then raise exception 'Decisão inválida'; end if;
select status into antigo from public.obrix_solicitacoes_assinatura where id=p_id for update;
if antigo is null or antigo not in ('recebida','em_analise') or antigo=p_status then raise exception 'Transição inválida'; end if;
update public.obrix_solicitacoes_assinatura set status=p_status where id=p_id;
insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(p_id,auth.uid(),antigo,p_status,trim(p_justificativa));
end $$;
revoke all on function obrix_admin_hml.decidir(uuid,text,text) from public,anon;
grant execute on function obrix_admin_hml.decidir(uuid,text,text) to authenticated;
create function public.obrix_hml_admin_decidir(p_id uuid,p_status text,p_justificativa text) returns void language sql security invoker set search_path='' as $$select obrix_admin_hml.decidir(p_id,p_status,p_justificativa)$$;
revoke all on function public.obrix_hml_admin_decidir(uuid,text,text) from public,anon;
grant execute on function public.obrix_hml_admin_decidir(uuid,text,text) to authenticated;
