-- Exclusivo de xavwkfgrnowmusbkbiea. Usa perfis reais apenas dentro desta transação revertida.
begin;
do $rls$
declare
  dono uuid; segundo uuid; outro uuid; empresa uuid; assinatura uuid;
  pagamento uuid; protocolo uuid; plano_teste text; estado text;
begin
  -- A conta com vínculo administrativo tem política própria e não é usada como cliente.
  select p.id, p.empresa_id, a.id into strict dono, empresa, assinatura
  from public.perfis p join public.assinaturas a on a.empresa_id = p.empresa_id
  where p.papel = 'proprietario' and not exists (select 1 from obrix_admin_hml.operadores o where o.user_id=p.id)
    and not exists (select 1 from public.obrix_solicitacoes_assinatura s where s.assinatura_id=a.id
                    and s.tipo='cancelamento' and s.status in ('recebida','em_analise'))
  limit 1;
  select p.id into strict outro from public.perfis p where p.empresa_id<>empresa and p.papel='proprietario'
    and not exists (select 1 from obrix_admin_hml.operadores o where o.user_id=p.id) limit 1;
  select p.id into strict segundo from public.perfis p where p.id not in (dono,outro)
    and not exists (select 1 from obrix_admin_hml.operadores o where o.user_id=p.id) limit 1;
  update public.perfis set empresa_id=empresa, papel='proprietario' where id=segundo;
  perform set_config('request.jwt.claim.sub', dono::text, true);
  foreach estado in array array['cancelado','inadimplente','vencido'] loop
    update public.assinaturas set plano='mensal', status=estado,periodo_inicio=now(),periodo_fim=now()+interval '30 days' where id=assinatura;
    set local role authenticated;
    begin
      insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo) values(dono,empresa,assinatura,'cancelamento');
      raise exception 'Cancelamento aceito em estado %',estado;
    exception when insufficient_privilege then null; end;
    reset role;
  end loop;
  update public.assinaturas set plano='permanente',status='ativo' where id=assinatura;
  set local role authenticated;
  begin
    insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo) values(dono,empresa,assinatura,'cancelamento');
    raise exception 'Cancelamento de permanente aceito';
  exception when insufficient_privilege then null; end;
  reset role;
  foreach plano_teste in array array['mensal','anual'] loop
    update public.assinaturas set plano=plano_teste,status='ativo',periodo_inicio=now(),periodo_fim=now()+interval '1 month' where id=assinatura;
    perform set_config('request.jwt.claim.sub', dono::text, true);
    set local role authenticated;
    insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo)
    values(dono,empresa,assinatura,'cancelamento') returning id into protocolo;
    perform set_config('request.jwt.claim.sub', segundo::text, true);
    if not exists (select 1 from public.obrix_solicitacoes_assinatura where id=protocolo) then raise exception 'Segundo proprietário sem leitura'; end if;
    reset role;
    update public.perfis set papel='usuario' where id=segundo;
    set local role authenticated;
    if exists (select 1 from public.obrix_solicitacoes_assinatura where id=protocolo) then raise exception 'Funcionário leu solicitação'; end if;
    begin
      insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo) values(segundo,empresa,assinatura,'cancelamento');
      raise exception 'Funcionário abriu solicitação';
    exception when insufficient_privilege then null; end;
    perform set_config('request.jwt.claim.sub', outro::text, true);
    if exists (select 1 from public.obrix_solicitacoes_assinatura where id=protocolo) then raise exception 'Leitura de outra empresa'; end if;
    begin
      insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo) values(outro,empresa,assinatura,'cancelamento');
      raise exception 'Escrita em outra empresa';
    exception when insufficient_privilege then null; end;
    reset role;
    update public.perfis set papel='proprietario' where id=segundo;
    update public.obrix_solicitacoes_assinatura set status='indeferida' where id=protocolo;
  end loop;
  update public.assinaturas set plano='mensal',status='cancelado' where id=assinatura;
  insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,status,aplicado_em,detalhes)
    values(empresa,assinatura,'efi','pix','mensal',39.90,gen_random_uuid()::text,'aprovado',now(),'{"homologacao_teste":true}') returning id into pagamento;
  perform set_config('request.jwt.claim.sub', dono::text, true);
  set local role authenticated;
  insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,pagamento_id,tipo)
    values(dono,empresa,assinatura,pagamento,'reembolso') returning id into protocolo;
  if not exists (select 1 from public.obrix_solicitacoes_assinatura where id=protocolo and status='recebida') then raise exception 'Reembolso posterior ao cancelamento bloqueado'; end if;
  reset role;
end $rls$;
rollback;
