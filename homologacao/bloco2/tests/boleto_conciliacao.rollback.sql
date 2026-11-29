begin;
do $teste$
declare e uuid; a uuid; p uuid; s uuid; outra uuid; u uuid; metodo text; plano text; fim timestamptz; antes jsonb; r jsonb; ref text; preco integer;
begin
 select user_id into strict u from obrix_admin_hml.operadores limit 1;
 perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
 begin perform public.obrix_hml_preparar_reembolso_cobranca(gen_random_uuid()); raise exception 'Operador indevido'; exception when insufficient_privilege then null; end;
 begin perform public.obrix_hml_programar_cancelamento(gen_random_uuid(),'Ensaio bloqueio administrativo'); raise exception 'Cancelamento indevido'; exception when insufficient_privilege then null; end;
 perform set_config('request.jwt.claim.sub',u::text,true);
 foreach plano in array array['mensal','anual'] loop
 insert into public.empresas(nome) values('B2 ROLLBACK CANCELAMENTO') returning id into e;
 fim:=now()+case when plano='mensal' then interval '1 month' else interval '1 year' end;
 insert into public.assinaturas(empresa_id,plano,status,periodo_inicio,periodo_fim) values(e,plano,'ativo',now(),fim) on conflict(empresa_id) do update set plano=excluded.plano,status='ativo',periodo_inicio=now(),periodo_fim=fim returning id into a;
 insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo,status) values(u,e,a,'cancelamento','em_analise') returning id into s;
 select to_jsonb(x) into antes from public.assinaturas x where id=a;
 perform public.obrix_hml_programar_cancelamento(s,'Ensaio cancelamento mensal e anual');
 r:=public.obrix_hml_programar_cancelamento(s,'Ensaio repetido na homologação');
 perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
 if (r->>'acesso_ate')::timestamptz is distinct from fim or r->>'ja_programado' is distinct from 'true' or (select to_jsonb(x) from public.assinaturas x where id=a) is distinct from antes or (select count(*) from obrix_admin_hml.decisoes where solicitacao_id=s)<>1 then raise exception 'Prazo ou histórico alterado'; end if;
 update obrix_admin_hml.cancelamentos_programados set acesso_ate=now()-interval '1 day' where solicitacao_id=s;
 update public.assinaturas set periodo_inicio=now()-interval '1 year',periodo_fim=now()-interval '1 day' where id=a;
 update public.assinaturas set plano='permanente' where id=a;
 perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
 if not exists(select 1 from public.assinaturas where id=a and public.assinaturas.plano='permanente' and status='ativo') then raise exception 'Permanente alterado'; end if;
 update public.assinaturas set plano=(case when fim>now()+interval '2 months' then 'anual' else 'mensal' end),periodo_fim=fim+interval '1 month' where id=a;
 perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
 if not exists(select 1 from public.assinaturas where id=a and status='ativo' and periodo_fim=fim+interval '1 month') then raise exception 'Renovação afetada'; end if;
 update public.assinaturas set periodo_fim=now()-interval '1 day' where id=a;
 perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
 if not exists(select 1 from public.assinaturas where id=a and status='cancelado' and periodo_fim=now()-interval '1 day') then raise exception 'Cancelamento vencido pendente'; end if;
 select to_jsonb(x) into antes from public.assinaturas x where id=a;
 perform obrix_admin_hml.encerrar_cancelamentos_vencidos();
 if (select to_jsonb(x) from public.assinaturas x where id=a) is distinct from antes then raise exception 'Encerramento duplicado'; end if;
 end loop;
 foreach metodo in array array['boleto','cartao'] loop
 insert into public.empresas(nome) values('B2 ROLLBACK REEMBOLSO') returning id into e;
 insert into public.assinaturas(empresa_id) values(e) on conflict(empresa_id) do update set empresa_id=excluded.empresa_id returning id into a;
 ref:=gen_random_uuid()::text;
 insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,provedor_pagamento_id,detalhes) values(e,a,'efi',metodo,'mensal',39.90,gen_random_uuid()::text,ref,'{"homologacao_teste":true,"serie":"bloco1-hml-v1"}') returning id into p;
 insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,pagamento_id,tipo,status) values(u,e,a,p,'reembolso','em_analise') returning id into s;
 begin perform public.obrix_hml_preparar_reembolso_cobranca(s); raise exception 'Pendente aceito'; exception when raise_exception then if sqlerrm<>'Pagamento inelegível' then raise; end if; end;
 perform public.obrix_hml_liquidar_v1(p,e,'cobrancas-h',ref,ref,3990,'BRL','paid');
 select to_jsonb(x) into antes from public.assinaturas x where id=a;
 r:=public.obrix_hml_preparar_reembolso_cobranca(s);
 if (r->>'centavos')::int is distinct from 3990 or r->>'procedimento' is distinct from (case when metodo='cartao' then 'estorno_cartao_efi' else 'devolucao_acordada_com_cliente' end) or public.obrix_hml_preparar_reembolso_cobranca(s) is distinct from r then raise exception 'Reserva incorreta'; end if;
 if metodo='cartao' then
 if public.obrix_hml_reservar_envio_cartao(s,u) is distinct from true or public.obrix_hml_reservar_envio_cartao(s,u) is distinct from false then raise exception 'Envio duplicado'; end if;
 end if;
 begin insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,pagamento_id,tipo,status) values(u,e,a,p,'reembolso','em_analise') returning id into outra; raise exception 'Pedido duplicado aceito'; exception when unique_violation then null; end;
 if (select count(*) from obrix_admin_hml.reservas_reembolso_cobrancas where pagamento_id=p)<>1 or (select to_jsonb(x) from public.assinaturas x where id=a) is distinct from antes or not exists(select 1 from public.pagamentos_assinatura where id=p and status='aprovado' and revertido_em is null) then raise exception 'Efeito financeiro indevido'; end if;
 if metodo='boleto' then
 begin perform public.obrix_hml_boleto_conciliar(s,'EXTRATO-ENSAIO',3990);raise exception 'Sem comprovante'; exception when no_data_found then null; end;
 perform public.obrix_hml_boleto_comprovante(s,'EXTRATO-ENSAIO',3990,encode(convert_to('%PDF-1.4 DOCUMENTO FICTICIO DE REGRESSAO','UTF8'),'base64'));
 perform public.obrix_hml_boleto_comprovante(s,'EXTRATO-ENSAIO',3990,encode(convert_to('%PDF-1.4 DOCUMENTO FICTICIO DE REGRESSAO','UTF8'),'base64'));
 if (public.obrix_hml_boleto_ler_comprovante(s)->>'centavos')::int<>3990 then raise exception 'Arquivo ausente';end if;
 begin perform public.obrix_hml_boleto_conciliar(s,'EXTRATO-ENSAIO',100);raise exception 'Valor divergente aceito';exception when raise_exception then if sqlerrm<>'Extrato divergente' then raise;end if;end;
 perform public.obrix_hml_boleto_conciliar(s,'EXTRATO-ENSAIO',3990);perform public.obrix_hml_boleto_conciliar(s,'EXTRATO-ENSAIO',3990);
 if not exists(select 1 from public.pagamentos_assinatura where id=p and status='reembolsado' and revertido_em is not null) or (select count(*) from obrix_admin_hml.decisoes where solicitacao_id=s and novo='concluida')<>1 then raise exception 'Conciliação de boleto inconsistente';end if;
 end if;
 end loop;
end $teste$;
rollback;