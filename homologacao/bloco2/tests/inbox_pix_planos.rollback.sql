-- Integração da caixa de entrada. Nenhum evento deste ensaio sai da transação.
begin;
do $ensaio$
declare
  preco numeric; tx text; e2e text; empresa uuid; assinatura uuid; pagamento uuid; antes jsonb; evento jsonb;
begin
  perform set_config('request.jwt.claim.role','service_role',true);
  foreach preco in array array[1.00,39.90,399.00] loop
    pagamento := gen_random_uuid();
    e2e := 'E' || left(replace(gen_random_uuid()::text,'-',''),31);
    tx := case when preco=1 then 'obrixhml' || left(replace(pagamento::text,'-',''),27)
               else 'obrix' || left(replace(pagamento::text,'-',''),30) end;
    insert into public.empresas(nome) values ('B2 ROLLBACK INBOX') returning id into empresa;
    insert into public.assinaturas(empresa_id) values(empresa) on conflict(empresa_id) do update set empresa_id=excluded.empresa_id returning id into assinatura;
    select to_jsonb(a) into antes from public.assinaturas a where a.id=assinatura;
    if preco<>1 then
      insert into public.pagamentos_assinatura(id,empresa_id,assinatura_id,provedor,metodo,plano,valor,idempotency_key,provedor_preferencia_id,detalhes)
      values (pagamento,empresa,assinatura,'efi','pix',case when preco=399 then 'anual' else 'mensal' end,preco,pagamento::text,tx,'{"serie":"bloco1-hml-v1","homologacao_teste":true}');
    end if;
    evento := public.obrix_hml_inbox_pix_receber(tx,e2e,preco);
    if evento->'inserido' is distinct from 'true'::jsonb or evento->'assinatura_ativada' is distinct from 'false'::jsonb then raise exception 'Inbox inválida'; end if;
    evento := public.obrix_hml_inbox_pix_receber(tx,e2e,preco);
    if evento->'inserido' is distinct from 'false'::jsonb then raise exception 'Evento duplicado'; end if;
    if (select to_jsonb(a) from public.assinaturas a where id=assinatura) is distinct from antes or
       exists(select 1 from public.pagamentos_assinatura where id=pagamento and aplicado_em is not null) then raise exception 'Inbox alterou acesso'; end if;
  end loop;
end $ensaio$;
rollback;
