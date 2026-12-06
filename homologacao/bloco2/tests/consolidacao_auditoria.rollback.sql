-- Fixture SQL transacional (ROLLBACK) para os achados A1, A2, A3, A4, M2 e M3 da auditoria do Bloco 2.
-- Executar exclusivamente contra o banco HML xavwkfgrnowmusbkbiea após aplicar 20261205203035_auditoria_bloco2_consolidacao.sql.
begin;
do $audit_b2$
declare
  op1 uuid; op2 uuid;
  e uuid; a uuid; p1 uuid; p2 uuid; s uuid;
  tx1 text; e2e1 text; tx2 text; e2e2 text; ref text;
  r_pix record;
  fim_p1 timestamptz;
begin
  select user_id into strict op1 from obrix_admin_hml.operadores order by user_id limit 1;
  -- Uma identidade HML existente satisfaz a FK. O papel temporário só existe nesta transação.
  select u.id into strict op2 from auth.users u where not exists
    (select 1 from obrix_admin_hml.operadores o where o.user_id = u.id) order by u.id limit 1;
  insert into obrix_admin_hml.operadores(user_id) values (op2) on conflict do nothing;

  if private.obrix_hml_eh_simulado('{"simulado":false}'::jsonb)
     or private.obrix_hml_eh_simulado('{}'::jsonb)
     or not private.obrix_hml_eh_simulado('{"simulado":"false"}'::jsonb)
     or not private.obrix_hml_eh_simulado('{"simulado":0}'::jsonb)
     or not private.obrix_hml_eh_simulado('{"simulado":null}'::jsonb)
     or not private.obrix_hml_eh_simulado('{"simulado":true}'::jsonb)
  then raise exception 'Classificação de simulação ambígua'; end if;

  -- === A1: Preservação de período pago futuro contíguo ao trial vigente ao reverter P2 durante o trial ===
  perform set_config('request.jwt.claim.sub', op1::text, true);
  insert into public.empresas(nome) values ('B2 AUDIT ROLLBACK A1') returning id into e;
  insert into public.assinaturas(empresa_id, plano, status, trial_inicio, trial_fim)
    values (e, 'teste', 'teste', now() - interval '1 day', now() + interval '6 days')
    on conflict (empresa_id) do update set plano = 'teste', status = 'teste', trial_inicio = excluded.trial_inicio, trial_fim = excluded.trial_fim
    returning id into a;
  tx1 := 'obrix' || left(replace(gen_random_uuid()::text, '-', ''), 30);
  e2e1 := 'E' || left(replace(gen_random_uuid()::text, '-', ''), 31);
  tx2 := 'obrix' || left(replace(gen_random_uuid()::text, '-', ''), 30);
  e2e2 := 'E' || left(replace(gen_random_uuid()::text, '-', ''), 31);
  insert into public.pagamentos_assinatura(empresa_id, assinatura_id, provedor, metodo, plano, valor, idempotency_key, provedor_preferencia_id, detalhes)
    values (e, a, 'efi', 'pix', 'mensal', 39.90, gen_random_uuid()::text, tx1, '{"serie":"bloco1-hml-v1","homologacao_teste":true,"simulado":false}') returning id into p1;
  perform public.obrix_hml_liquidar_v1(p1, e, 'pix-h', tx1, e2e1, 3990, 'BRL', 'CONCLUIDA');
  select periodo_fim into strict fim_p1 from public.assinaturas where id = a;
  insert into public.pagamentos_assinatura(empresa_id, assinatura_id, provedor, metodo, plano, valor, idempotency_key, provedor_preferencia_id, detalhes)
    values (e, a, 'efi', 'pix', 'mensal', 39.90, gen_random_uuid()::text, tx2, '{"serie":"bloco1-hml-v1","homologacao_teste":true}') returning id into p2;
  perform public.obrix_hml_liquidar_v1(p2, e, 'pix-h', tx2, e2e2, 3990, 'BRL', 'CONCLUIDA');
  perform public.obrix_hml_registrar_devolucoes_pix(p2, e, tx2, e2e2, jsonb_build_array(jsonb_build_object('id', 'revp2', 'status', 'DEVOLVIDO', 'centavos', 3990)));
  if not exists (select 1 from public.assinaturas where id = a and status = 'ativo' and plano = 'mensal' and periodo_fim = fim_p1) then
    raise exception 'A1 falhou: período pago contíguo ao trial foi apagado na reversão de P2';
  end if;

  -- === A2 + A3: Estorno de cartão multi-operador + encerramento automático após refunded ===
  insert into public.empresas(nome) values ('B2 AUDIT ROLLBACK A2A3') returning id into e;
  insert into public.assinaturas(empresa_id) values (e) on conflict (empresa_id) do update set empresa_id = excluded.empresa_id returning id into a;
  ref := '99' || floor(100000 + random() * 899999)::text;
  insert into public.pagamentos_assinatura(empresa_id, assinatura_id, provedor, metodo, plano, valor, idempotency_key, provedor_pagamento_id, detalhes)
    values (e, a, 'efi', 'cartao', 'mensal', 39.90, gen_random_uuid()::text, ref, '{"serie":"bloco1-hml-v1","homologacao_teste":true}') returning id into p1;
  perform public.obrix_hml_liquidar_v1(p1, e, 'cobrancas-h', ref, ref, 3990, 'BRL', 'paid');
  insert into public.obrix_solicitacoes_assinatura(user_id, empresa_id, assinatura_id, pagamento_id, tipo, status)
    values (op1, e, a, p1, 'reembolso', 'em_analise') returning id into s;
  -- Operador 1 prepara reserva; Operador 2 (diferente!) executa reserva de envio único (A3).
  perform set_config('request.jwt.claim.sub', op1::text, true);
  perform public.obrix_hml_preparar_reembolso_cobranca(s);
  if public.obrix_hml_reservar_envio_cartao(s, op2) is distinct from true then
    raise exception 'A3 falhou: operador autorizado distinto foi bloqueado indevidamente';
  end if;
  if public.obrix_hml_reservar_envio_cartao(s, op1) is distinct from false then
    raise exception 'A3 falhou: segundo envio de cartão foi aceito';
  end if;
  -- Confirmação de refunded na Efí + encerramento automático da solicitação (A2).
  perform public.obrix_hml_estado_efi_v1(p1, e, ref, 'refunded');
  if obrix_admin_hml.concluir_solicitacoes_cartao() <> 1 or obrix_admin_hml.concluir_solicitacoes_cartao() <> 0 then
    raise exception 'A2 falhou: conclusão automática do estorno de cartão inconsistente';
  end if;
  if not exists (select 1 from public.obrix_solicitacoes_assinatura where id = s and status = 'concluida')
     or (select count(*) from obrix_admin_hml.decisoes where solicitacao_id = s and novo = 'concluida' and operador_id = op2) <> 1 then
    raise exception 'A2 falhou: status ou histórico de decisão de cartão incorreto';
  end if;

  -- === A4 + M2: Conciliação assistida de Pix em múltiplas parciais com detalhes.simulado = false ===
  insert into public.empresas(nome) values ('B2 AUDIT ROLLBACK A4') returning id into e;
  insert into public.assinaturas(empresa_id) values (e) on conflict (empresa_id) do update set empresa_id = excluded.empresa_id returning id into a;
  tx1 := 'obrix' || left(replace(gen_random_uuid()::text, '-', ''), 30);
  e2e1 := 'E' || left(replace(gen_random_uuid()::text, '-', ''), 31);
  insert into public.pagamentos_assinatura(empresa_id, assinatura_id, provedor, metodo, plano, valor, idempotency_key, provedor_preferencia_id, detalhes)
    values (e, a, 'efi', 'pix', 'mensal', 39.90, gen_random_uuid()::text, tx1, '{"serie":"bloco1-hml-v1","homologacao_teste":true,"simulado":false}') returning id into p1;
  perform public.obrix_hml_liquidar_v1(p1, e, 'pix-h', tx1, e2e1, 3990, 'BRL', 'CONCLUIDA');
  insert into public.obrix_solicitacoes_assinatura(user_id, empresa_id, assinatura_id, pagamento_id, tipo, status)
    values (op1, e, a, p1, 'reembolso', 'em_analise') returning id into s;
  set local role authenticated;
  select * into strict r_pix from public.obrix_hml_preparar_devolucao_pix(s);
  reset role;
  -- N5. Uma devolução de valor integral não pode ser conciliada como múltiplas parciais.
  begin
    perform public.obrix_hml_registrar_devolucoes_pix(p1,e,tx1,e2e1,
      jsonb_build_array(jsonb_build_object('id',r_pix.devolucao_id,'status','DEVOLVIDO','centavos',3990)));
    set local role authenticated;
    begin
      perform public.obrix_hml_pix_conciliar_multiplas(s,'Apenas uma devolução de valor integral');
      raise exception 'Devolução única tratada como múltipla';
    exception when raise_exception then
      if sqlerrm <> 'Soma confirmada de devoluções Pix divergente' then raise; end if;
    end;
    reset role;
    if (select status from public.obrix_solicitacoes_assinatura where id=s)<>'em_analise'
       or exists(select 1 from obrix_admin_hml.decisoes where solicitacao_id=s)
    then raise exception 'Conciliação recusada produziu efeito'; end if;
    raise sqlstate 'Z0902';
  exception when sqlstate 'Z0902' then null; end;
  perform public.obrix_hml_registrar_devolucoes_pix(p1, e, tx1, e2e1, jsonb_build_array(jsonb_build_object('id', 'pA', 'status', 'DEVOLVIDO', 'centavos', 1000)));
  perform public.obrix_hml_registrar_devolucoes_pix(p1, e, tx1, e2e1, jsonb_build_array(jsonb_build_object('id', r_pix.devolucao_id, 'status', 'DEVOLVIDO', 'centavos', 2990)));
  -- Automação estrita mantém em análise por divergência com reserva 1:1.
  perform obrix_admin_hml.concluir_solicitacoes_pix();
  if not exists (select 1 from public.obrix_solicitacoes_assinatura where id = s and status = 'em_analise') then
    raise exception 'A4 falhou: automação não deveria fechar divergência 1:1';
  end if;
  -- A conciliação é invocada pelo mesmo papel SQL usado pelo aplicativo.
  set local role authenticated;
  -- Não-admin é bloqueado.
  perform set_config('request.jwt.claim.sub', gen_random_uuid()::text, true);
  begin
    perform public.obrix_hml_pix_conciliar_multiplas(s, 'Tentativa sem privilégio administrativo');
    raise exception 'A4 falhou: não-admin aceito';
  exception when insufficient_privilege then null;
  end;
  -- Operador autorizado conclui de forma idempotente.
  perform set_config('request.jwt.claim.sub', op1::text, true);
  if public.obrix_hml_pix_conciliar_multiplas(s, 'Conferidas duas devoluções parciais somando 39,90 na Efí') <> 'conciliado'
     or public.obrix_hml_pix_conciliar_multiplas(s, 'Conferidas duas devoluções parciais somando 39,90 na Efí') <> 'conciliado' then
    raise exception 'A4 falhou: conciliação assistida não idempotente';
  end if;
  reset role;
  if not exists (select 1 from public.obrix_solicitacoes_assinatura where id = s and status = 'concluida')
     or (select count(*) from obrix_admin_hml.decisoes where solicitacao_id = s and novo = 'concluida') <> 1 then
    raise exception 'A4 falhou: conclusão ou decisão não registrada';
  end if;

  -- === M3: Pendência deduplicada para cancelamento vencido com pagamento legado sem periodo_concedido_fim ===
  insert into public.empresas(nome) values ('B2 AUDIT ROLLBACK M3') returning id into e;
  insert into public.assinaturas(empresa_id, plano, status, periodo_inicio, periodo_fim)
    values (e, 'mensal', 'ativo', now() - interval '2 months', now() - interval '1 day')
    on conflict (empresa_id) do update set plano = 'mensal', status = 'ativo', periodo_inicio = excluded.periodo_inicio, periodo_fim = excluded.periodo_fim
    returning id into a;
  insert into public.pagamentos_assinatura(empresa_id, assinatura_id, provedor, metodo, plano, valor, idempotency_key, status, aplicado_em, periodo_concedido_inicio, periodo_concedido_fim)
    values (e, a, 'efi', 'pix', 'mensal', 39.90, gen_random_uuid()::text, 'aprovado', now() - interval '2 months', null, null);
  insert into public.obrix_solicitacoes_assinatura(user_id, empresa_id, assinatura_id, tipo, status)
    values (op1, e, a, 'cancelamento', 'em_analise') returning id into s;
  insert into obrix_admin_hml.cancelamentos_programados(solicitacao_id, assinatura_id, operador_id, acesso_ate, justificativa)
    select s, a, op1, periodo_fim, 'Ensaio M3 pagamento legado' from public.assinaturas where id = a;
  perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
  perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
  if (select count(*) from obrix_admin_hml.pendencias_conciliacao where assinatura_id = a) <> 1 then
    raise exception 'M3 falhou: pendência de conciliação não registrada ou duplicada';
  end if;
end $audit_b2$;

-- N5. Exercita a RPC legada com o mesmo papel do serviço. Dados sintéticos internos sob ROLLBACK.
do $legado$
declare
  op uuid; empresa uuid; assinatura uuid; pagamento uuid; pedido uuid; programado uuid;
  devolucao text; e2e text; marcador jsonb; resultado jsonb; antes jsonb;
begin
  select user_id into strict op from obrix_admin_hml.operadores order by user_id limit 1;
  insert into public.empresas(nome) values ('HML N5 ROLLBACK') returning id into empresa;
  insert into public.assinaturas(empresa_id,plano,status)
    values(empresa,'permanente','cancelado') on conflict (empresa_id) do update
    set plano='permanente',status='cancelado' returning id into assinatura;
  select to_jsonb(a) into antes from public.assinaturas a where a.id=assinatura;
  devolucao := replace(gen_random_uuid()::text,'-','');
  e2e := 'E' || left(devolucao,31);
  insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,provedor_pagamento_id,status,aplicado_em,detalhes)
    values(empresa,assinatura,'efi','pix','mensal',39.90,gen_random_uuid()::text,e2e,'aprovado',now(),'{"homologacao_teste":true}') returning id into pagamento;
  insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,pagamento_id,tipo,status)
    values(op,empresa,assinatura,pagamento,'reembolso','em_analise') returning id into pedido;
  insert into obrix_admin_hml.devolucoes_pix(solicitacao_id,pagamento_id,devolucao_id,e2eid,valor,operador_id)
    values(pedido,pagamento,devolucao,e2e,39.90,op);
  insert into obrix_admin_hml.confirmacoes_reembolso(solicitacao_id,pagamento_id,devolucao_id,e2eid,valor)
    values(pedido,pagamento,devolucao,e2e,39.90);
  for marcador in select value from jsonb_array_elements('["false",0,null,true]'::jsonb) loop
    update public.pagamentos_assinatura set detalhes=jsonb_build_object('homologacao_teste',true,'simulado',marcador) where id=pagamento;
    set local role service_role;
    begin
      perform obrix_admin_hml.finalizar_reembolso(pedido);
      raise exception 'Marcador inválido aceito';
    exception when raise_exception then
      if sqlerrm <> 'Pagamento comercial de ensaio incompatível' then raise; end if;
    end;
    reset role;
    if exists (select 1 from obrix_admin_hml.decisoes where solicitacao_id=pedido)
       or not exists (select 1 from public.pagamentos_assinatura where id=pagamento and revertido_em is null)
    then raise exception 'Efeito de marcador inválido'; end if;
  end loop;
  update public.pagamentos_assinatura set detalhes='{"homologacao_teste":true,"simulado":false}' where id=pagamento;
  -- A subtransação valida o limite do cancelamento e é revertida antes da prova do plano permanente.
  begin
    update public.assinaturas set plano='anual',status='ativo',trial_fim=now() - interval '1 day',
      trial_inicio=now() - interval '8 days' where id=assinatura;
    insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,status,aplicado_em,periodo_concedido_inicio,periodo_concedido_fim)
      values(empresa,assinatura,'efi','pix','mensal',39.90,gen_random_uuid()::text,'aprovado',now()-interval '1 day',now()-interval '1 day',now()+interval '29 days');
    insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo,status)
      values(op,empresa,assinatura,'cancelamento','concluida') returning id into programado;
    insert into obrix_admin_hml.cancelamentos_programados(solicitacao_id,assinatura_id,operador_id,acesso_ate,justificativa)
      values(programado,assinatura,op,now()+interval '8 days','Limite de teste HML N1');
    set local role service_role;
    resultado := obrix_admin_hml.finalizar_reembolso(pedido);
    reset role;
    if not exists (select 1 from public.assinaturas where id=assinatura and plano='mensal' and status='ativo'
      and periodo_fim=now()+interval '8 days') then raise exception 'Cancelamento ignorado no fluxo legado'; end if;
    raise sqlstate 'Z0901';
  exception when sqlstate 'Z0901' then null; end;
  set local role service_role;
  resultado := obrix_admin_hml.finalizar_reembolso(pedido);
  if resultado->>'acao' is distinct from 'preservar_permanente' or resultado->>'finalizado' is distinct from 'true'
    or obrix_admin_hml.finalizar_reembolso(pedido) is distinct from resultado then raise exception 'Reversão legada incorreta'; end if;
  reset role;
  if (select to_jsonb(a) from public.assinaturas a where a.id=assinatura) is distinct from antes
    or (select count(*) from obrix_admin_hml.decisoes where solicitacao_id=pedido) <> 1 then raise exception 'Permanente ou histórico alterado'; end if;
end $legado$;
rollback;
