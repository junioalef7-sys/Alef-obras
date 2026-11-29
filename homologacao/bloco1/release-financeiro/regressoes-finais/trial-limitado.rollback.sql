begin;
do $regression$
declare
 empresa uuid; assinatura uuid; pagamento uuid;
 e2e text := 'E'||left(replace(gen_random_uuid()::text,'-',''),31);
 transacao text := 'obrix'||left(replace(gen_random_uuid()::text,'-',''),30);
 devolucao jsonb := '[{"id":"ensaio1","centavos":3990,"status":"DEVOLVIDO"}]';
 resposta text; persistido text; original text; limite timestamptz := now()+interval '1 day';
begin
 insert into public.empresas(nome) values('OBRIX REGRESSAO PIX TRIAL ISOLADA') returning id into empresa;
 insert into public.assinaturas(empresa_id,trial_inicio,trial_fim) values(empresa,now()-interval '2 days',now()+interval '5 days')
 on conflict(empresa_id) do update set trial_fim=excluded.trial_fim returning id into assinatura;
 insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,provedor_preferencia_id,detalhes)
 values(empresa,assinatura,'efi','pix','mensal',39.90,gen_random_uuid()::text,transacao,'{"serie":"bloco1-hml-v1","homologacao_teste":true}') returning id into pagamento;

 perform public.obrix_hml_liquidar_v1(pagamento,empresa,'pix-h',transacao,e2e,3990,'BRL','CONCLUIDA');
 with pedido as (insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,tipo,status)
 select user_id,empresa,assinatura,'cancelamento','em_analise' from obrix_admin_hml.operadores limit 1 returning id,user_id)
 insert into obrix_admin_hml.cancelamentos_programados(solicitacao_id,assinatura_id,operador_id,acesso_ate,justificativa)
 select id,assinatura,user_id,limite,'Ensaio transacional do limite do trial' from pedido;
 perform public.obrix_hml_registrar_devolucoes_pix(pagamento,empresa,transacao,e2e,devolucao);
 if not exists(select 1 from public.assinaturas where id=assinatura and status='teste' and trial_fim=limite) then
 raise exception 'Trial além do cancelamento: dias restantes %, limite 1',(select extract(day from trial_fim-now()) from public.assinaturas where id=assinatura); end if;

end $regression$;
rollback;