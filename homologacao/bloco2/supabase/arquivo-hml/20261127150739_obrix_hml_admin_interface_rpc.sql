create function public.obrix_hml_admin_autorizado() returns boolean language sql stable security invoker set search_path='' as $$select obrix_admin_hml.autorizado()$$;
revoke all on function public.obrix_hml_admin_autorizado() from public,anon;
grant execute on function public.obrix_hml_admin_autorizado() to authenticated;
grant select on obrix_admin_hml.decisoes to authenticated;
create policy admin_decisoes_leitura on obrix_admin_hml.decisoes for select to authenticated using ((select obrix_admin_hml.autorizado()));
create function public.obrix_hml_admin_historico(p_id uuid) returns table(anterior text,novo text,justificativa text,criado_em timestamptz) language sql stable security invoker set search_path='' as $$select d.anterior,d.novo,d.justificativa,d.criado_em from obrix_admin_hml.decisoes d where d.solicitacao_id=p_id and obrix_admin_hml.autorizado() order by d.criado_em desc$$;
revoke all on function public.obrix_hml_admin_historico(uuid) from public,anon;
grant execute on function public.obrix_hml_admin_historico(uuid) to authenticated;
