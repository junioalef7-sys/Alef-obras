create function obrix_admin_hml.concluir_solicitacoes_pix() returns integer
language plpgsql set search_path='' as $$
declare pedido record; total integer:=0;
begin
 for pedido in select s.id,d.operador_id from public.obrix_solicitacoes_assinatura s
 join public.pagamentos_assinatura p on p.id=s.pagamento_id and p.assinatura_id=s.assinatura_id and p.empresa_id=s.empresa_id
 join obrix_admin_hml.devolucoes_pix d on d.solicitacao_id=s.id and d.pagamento_id=p.id
 join private.obrix_hml_pix_devolucoes f on f.pagamento_id=p.id and f.devolucao_id=d.devolucao_id and f.e2eid=d.e2eid and f.centavos=d.valor*100
 where s.tipo='reembolso' and s.status='em_analise' and p.status='reembolsado' and p.revertido_em is not null and p.provedor='efi' and p.metodo='pix' and not(p.detalhes ? 'simulado') and p.detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
 and p.valor*100=(select sum(x.centavos) from private.obrix_hml_pix_devolucoes x where x.pagamento_id=p.id)
 order by s.criado_em,s.id limit 100 for update of s skip locked
 loop
 update public.obrix_solicitacoes_assinatura set status='concluida' where id=pedido.id;
 insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(pedido.id,pedido.operador_id,'em_analise','concluida','Conciliação automática da devolução integral Pix vinculada à reserva administrativa.');
 total:=total+1;
 end loop; return total;
end $$;
revoke all on function obrix_admin_hml.concluir_solicitacoes_pix() from public,anon,authenticated;
select cron.schedule('obrix-hml-concluir-solicitacoes-pix','* * * * *','select obrix_admin_hml.concluir_solicitacoes_pix()');