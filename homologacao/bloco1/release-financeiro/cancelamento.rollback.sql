begin;
do $test$
declare emp uuid; ass uuid; pag uuid; r jsonb; m text; plano text; cents integer; origem text; estado text; ref text; inicio timestamptz; fim timestamptz; esperado timestamptz; scenario text; falhou boolean;
begin
 foreach m in array array['pix','cartao','boleto'] loop
 foreach plano in array array['mensal','anual'] loop
 insert into public.empresas(nome) values('FIXTURE TRANSACIONAL BLOCO 1') returning id into emp;
 insert into public.assinaturas(empresa_id,trial_inicio,trial_fim) values(emp,now()-interval '8 days',now()-interval '1 day') on conflict (empresa_id) do update set trial_inicio=excluded.trial_inicio,trial_fim=excluded.trial_fim returning id into ass;
 cents:=case when plano='mensal' then 3990 else 39900 end;
 ref:=case when m='pix' then 'E'||left(replace(gen_random_uuid()::text,'-',''),31) else gen_random_uuid()::text end;
 origem:=case when m='pix' then 'pix-h' else 'cobrancas-h' end;
 estado:=case when m='pix' then 'CONCLUIDA' else 'paid' end;
 insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,provedor_preferencia_id,provedor_pagamento_id,detalhes)
 values(emp,ass,'efi',m,plano,cents/100.0,gen_random_uuid()::text,ref,ref,'{"serie":"bloco1-hml-v1","homologacao_teste":true}') returning id into pag;
 update public.pagamentos_assinatura set detalhes=detalhes||'{"simulado":true}'::jsonb where id=pag;
 begin perform public.obrix_hml_liquidar_v1(pag,emp,origem,ref,ref,cents,'BRL',estado); raise exception 'Simulado aceito'; exception when raise_exception then if sqlerrm<>'Origem ou moeda inválida' then raise; end if; end;
 update public.pagamentos_assinatura set detalhes=detalhes-'simulado' where id=pag;
 foreach scenario in array array['valor','moeda','origem','empresa','pendente','recusado','cancelado','baixa manual','identificador'] loop
 falhou:=false;
 begin
 perform public.obrix_hml_liquidar_v1(pag,case when scenario='empresa' then gen_random_uuid() else emp end,case when scenario='origem' then 'interna' else origem end,case when scenario='identificador' then 'outro' else ref end,ref,case when scenario='valor' then 100 else cents end,case when scenario='moeda' then 'USD' else 'BRL' end,case scenario when 'baixa manual' then 'settled' when 'pendente' then 'waiting' when 'recusado' then 'unpaid' when 'cancelado' then 'canceled' else estado end);
 exception when raise_exception or no_data_found then falhou:=true;
 end;
 if not falhou then raise exception 'Cenário indevidamente aceito: %',scenario; end if;
 end loop;
 if exists(select 1 from private.obrix_hml_liquidacoes_v1 where pagamento_id=pag) then raise exception 'Efeito parcial'; end if;
 -- Cada meio cobre uma situação de assinatura diferente.
 if m='boleto' then update public.assinaturas set status='ativo',plano='permanente' where id=ass;
 elsif m='cartao' then update public.assinaturas set status='ativo',plano='mensal',periodo_inicio=now(),periodo_fim=now()+interval '17 days' where id=ass;
 end if;
 r:=public.obrix_hml_liquidar_v1(pag,emp,origem,ref,ref,cents,'BRL',estado);
 if r->>'duplicado'<>'false' then raise exception 'Primeira aplicação inválida'; end if;
 select periodo_fim into fim from public.assinaturas where id=ass;
 inicio:=now()+case when m='cartao' then interval '17 days' else interval '0 days' end;
 esperado:=inicio+case when plano='mensal' then interval '1 month' else interval '1 year' end;
 if m='boleto' then
 if not exists(select 1 from public.assinaturas where id=ass and public.assinaturas.plano='permanente' and periodo_fim is null) then raise exception 'Permanente alterado'; end if;
 elsif fim is distinct from esperado then raise exception 'Vencimento incorreto'; end if;
 r:=public.obrix_hml_liquidar_v1(pag,emp,origem,ref,ref,cents,'BRL',estado);
 if r->>'duplicado'<>'true' or (select periodo_fim from public.assinaturas where id=ass) is distinct from fim then raise exception 'Duplicação'; end if;
 if m='pix' then
 insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,status,aplicado_em,periodo_concedido_inicio,periodo_concedido_fim)
 values(emp,ass,'efi','pix','anual',399,gen_random_uuid()::text,'aprovado',now(),now()+interval '90 days',now()+interval '455 days');
 if plano='anual' then
 with pedido as (insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo,status) select user_id,emp,ass,'cancelamento','em_analise' from obrix_admin_hml.operadores limit 1 returning id,user_id)
 insert into obrix_admin_hml.cancelamentos_programados(solicitacao_id,assinatura_id,operador_id,acesso_ate,justificativa) select id,ass,user_id,now()+interval '7 days','Ensaio de preservação do cancelamento' from pedido;
 insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,status,aplicado_em,periodo_concedido_inicio,periodo_concedido_fim)
 values(emp,ass,'efi','pix','mensal',39.90,gen_random_uuid()::text,'aprovado',now()-interval '2 days',now()-interval '2 days',now()+interval '28 days');
 end if;
 end if;
 if m='pix' then
 begin perform public.obrix_hml_registrar_devolucoes_pix(pag,gen_random_uuid(),ref,ref,jsonb_build_array(jsonb_build_object('id','r1','status','DEVOLVIDO','centavos',100))); raise exception 'Empresa indevida'; exception when no_data_found then null; end;
 if public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','r1','status','DEVOLVIDO','centavos',100)))<>'devolucao_parcial' or public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','r1','status','DEVOLVIDO','centavos',100)))<>'devolucao_parcial' then raise exception 'Parcial inválida'; end if;
 perform public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','r2','status','DEVOLVIDO','centavos',150)));
 begin perform public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','r1','status','DEVOLVIDO','centavos',106))); raise exception 'Divergência aceita'; exception when raise_exception then if sqlerrm<>'Devolução conflitante' then raise; end if; end;
 begin perform public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','excesso','status','DEVOLVIDO','centavos',cents+1))); raise exception 'Excesso aceito'; exception when raise_exception then if sqlerrm<>'Devolução excedente' then raise; end if; end;
 if (select sum(centavos) from private.obrix_hml_pix_devolucoes where pagamento_id=pag)<>250 or (select periodo_fim from public.assinaturas where id=ass) is distinct from fim then raise exception 'Efeito parcial inválido'; end if;
 if public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','r3','status','DEVOLVIDO','centavos',cents-250)))<>'reembolsado' then raise exception 'Integral inválida'; end if;
 perform public.obrix_hml_registrar_devolucoes_pix(pag,emp,ref,ref,jsonb_build_array(jsonb_build_object('id','r3','status','DEVOLVIDO','centavos',cents-250)));
 end if;
 -- Regressão A3/M3: estorno case-insensitive reverte assinatura não permanente e preserva permanente.
 perform public.obrix_hml_estado_efi_v1(pag,emp,ref,case when m='pix' then 'devolvido' else 'REFUNDED' end);
 if not exists(select 1 from public.pagamentos_assinatura where id=pag and status='reembolsado' and revertido_em is not null) then
   raise exception 'Reversão não registrada em pagamentos_assinatura';
 end if;
 if m='boleto' then
   if not exists(select 1 from public.assinaturas where id=ass and public.assinaturas.plano='permanente' and periodo_fim is null) then
     raise exception 'Assinatura permanente alterada na reversão';
   end if;
 elsif m='pix' and plano='anual' then
   if not exists(select 1 from public.assinaturas where id=ass and status='ativo' and periodo_inicio=now()-interval '2 days' and periodo_fim=now()+interval '7 days') then raise exception 'Período vigente perdido ou antecipado'; end if;
 elsif m='pix' then
   if not exists(select 1 from public.assinaturas where id=ass and status='cancelado' and periodo_fim is null) then
     raise exception 'Assinatura sem outro pagamento vigente não foi cancelada na reversão';
   end if;
 end if;
 end loop;end loop;
end;
$test$;
rollback;


