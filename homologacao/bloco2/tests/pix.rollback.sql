begin;
do $t$
declare e uuid; a uuid; p uuid; s uuid; u uuid; tx text:='obrix'||left(replace(gen_random_uuid()::text,'-',''),30); rec text:='E'||left(replace(gen_random_uuid()::text,'-',''),31); r record; rr record;
begin
 select user_id into strict u from obrix_admin_hml.operadores limit 1;
 perform set_config('request.jwt.claim.sub',u::text,true);
 insert into public.empresas(nome) values('B2 ROLLBACK PIX') returning id into e;
 insert into public.assinaturas(empresa_id) values(e) on conflict(empresa_id) do update set empresa_id=excluded.empresa_id returning id into a;
 insert into public.pagamentos_assinatura(empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,provedor_preferencia_id,detalhes) values(e,a,'efi','pix','mensal',39.90,gen_random_uuid()::text,tx,'{"serie":"bloco1-hml-v1","homologacao_teste":true}') returning id into p;
 perform public.obrix_hml_liquidar_v1(p,e,'pix-h',tx,rec,3990,'BRL','CONCLUIDA');
 insert into public.obrix_solicitacoes_assinatura(user_id,empresa_id,assinatura_id,pagamento_id,tipo,status) values(u,e,a,p,'reembolso','em_analise') returning id into s;
 select * into strict r from public.obrix_hml_preparar_devolucao_pix(s);
 select * into strict rr from public.obrix_hml_preparar_devolucao_pix(s);
 if r.devolucao_id is distinct from rr.devolucao_id or r.e2eid is distinct from rec or r.valor<>39.90 or (select count(*) from obrix_admin_hml.devolucoes_pix where pagamento_id=p)<>1 then raise exception 'Reserva Pix divergente'; end if;
 update public.pagamentos_assinatura set detalhes=detalhes||'{"simulado":true}'::jsonb where id=p;
 begin perform public.obrix_hml_preparar_devolucao_pix(s); raise exception 'Simulação aceita'; exception when raise_exception then if sqlerrm<>'Pagamento simulado não elegível para devolução' then raise;end if; end;
end $t$;
rollback;