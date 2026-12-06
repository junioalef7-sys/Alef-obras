-- Somente em homologação. Nenhuma consulta à tabela de segredos.
begin;
do $checks$
declare
  t timestamptz := now(); f regprocedure; plano jsonb;
begin
  foreach f in array array[
    'public.obrix_hml_efi_cron_autorizar(text)'::regprocedure,
    'public.obrix_hml_efi_reservar_notificacao(text)'::regprocedure,
    'public.obrix_hml_efi_finalizar_notificacao(text,text)'::regprocedure,
    'public.obrix_hml_efi_listar_notificacoes_pendentes(integer)'::regprocedure
  ] loop
    if has_function_privilege('anon',f,'execute') or has_function_privilege('authenticated',f,'execute')
       or not has_function_privilege('service_role',f,'execute') then raise exception 'ACL de serviço divergente em %', f; end if;
  end loop;
  if has_schema_privilege('service_role','private','usage') then raise exception 'Esquema privado aberto ao serviço'; end if;
  set local role service_role;
  plano := obrix_admin_hml.planejar_reversao(t,null,true,'{}');
  if plano->>'acao' is distinct from 'preservar_permanente' then raise exception 'Permanente perdido'; end if;
  plano := obrix_admin_hml.planejar_reversao(t,t+interval '1 day',false,
    array[tstzrange(t+interval '1 day',t+interval '31 days','[)')]);
  if plano->>'acao' is distinct from 'preservar_periodos' or (plano->>'inicio')::timestamptz is distinct from t+interval '1 day'
    then raise exception 'Trial contíguo incorreto'; end if;
  plano := obrix_admin_hml.planejar_reversao(t,t+interval '1 day',false,
    array[tstzrange(t+interval '2 days',t+interval '32 days','[)')]);
  if plano->>'acao' is distinct from 'revisao_manual' then raise exception 'Período futuro antecipado'; end if;
  reset role;
  if exists(select 1 from pg_class c where c.oid in ('public.obrix_hml_pix_devolucao_teste'::regclass,'private.obrix_hml_efi_cobrancas_inbox'::regclass)
    and (not c.relrowsecurity or has_table_privilege('authenticated',c.oid,'select,insert,update,delete') or has_table_privilege('anon',c.oid,'select,insert,update,delete')))
    then raise exception 'Exposição de tabela interna'; end if;
end $checks$;
rollback;
