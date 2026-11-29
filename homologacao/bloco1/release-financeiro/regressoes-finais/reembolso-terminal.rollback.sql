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

 foreach original in array array['cancelado','estornado'] loop
 begin
 update public.pagamentos_assinatura set status=original where id=pagamento;
 resposta:=public.obrix_hml_registrar_devolucoes_pix(pagamento,empresa,transacao,e2e,devolucao);
 select status into strict persistido from public.pagamentos_assinatura where id=pagamento;
 if resposta is distinct from 'reembolsado' or persistido is distinct from resposta then raise exception 'Retorno %, persistido %, origem %',resposta,persistido,original; end if;
 perform public.obrix_hml_registrar_devolucoes_pix(pagamento,empresa,transacao,e2e,devolucao);
 if (select count(*) from private.obrix_hml_pix_devolucoes where pagamento_id=pagamento)<>1 then raise exception 'Duplicidade'; end if;
 raise exception using errcode='P1777',message='desfazer apenas este cenário';
 exception when sqlstate 'P1777' then null; end;
 end loop;
end $regression$;
rollback;