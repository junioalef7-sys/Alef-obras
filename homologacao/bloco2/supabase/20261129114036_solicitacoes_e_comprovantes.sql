alter publication supabase_realtime add table public.obrix_solicitacoes_assinatura;

create function obrix_admin_hml.bloquear_cancelamento_repetido() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 -- Só examina o contrato do proprietário autenticado. As políticas da tabela validam o INSERT.
 if exists(select 1 from public.perfis where id=auth.uid() and empresa_id=new.empresa_id and papel='proprietario') then
   perform 1 from public.assinaturas where id=new.assinatura_id and empresa_id=new.empresa_id for update;
   if exists(select 1 from public.assinaturas a join obrix_admin_hml.cancelamentos_programados c on c.assinatura_id=a.id and c.acesso_ate=a.periodo_fim
      where a.id=new.assinatura_id and a.empresa_id=new.empresa_id) then
     raise exception 'Cancelamento já registrado para este vencimento' using errcode='23505';
   end if;
 end if;
 return new;
end $$;
revoke all on function obrix_admin_hml.bloquear_cancelamento_repetido() from public,anon,authenticated;
create trigger obrix_hml_cancelamento_ja_programado before insert on public.obrix_solicitacoes_assinatura
for each row when(new.tipo='cancelamento') execute function obrix_admin_hml.bloquear_cancelamento_repetido();

create table obrix_admin_hml.comprovantes_boleto(
 solicitacao_id uuid primary key references public.obrix_solicitacoes_assinatura(id),
 pagamento_id uuid not null unique references public.pagamentos_assinatura(id),
 referencia text not null unique, centavos integer not null check(centavos>0),
 arquivo bytea not null, sha256 text not null unique, operador_id uuid not null,
 registrado_em timestamptz not null default now(), conciliado_em timestamptz, conciliado_por uuid);
revoke all on obrix_admin_hml.comprovantes_boleto from public,anon,authenticated;

create function public.obrix_hml_admin_listar_v2() returns table(id uuid,user_id uuid,tipo text,status text,criado_em timestamptz,nome text,email text,valor numeric,metodo text,comprovante boolean)
language sql stable security definer set search_path='' as $$
select l.*,p.metodo,(c.solicitacao_id is not null) from obrix_admin_hml.listar() l
join public.obrix_solicitacoes_assinatura s on s.id=l.id
left join public.pagamentos_assinatura p on p.id=s.pagamento_id and p.empresa_id=s.empresa_id and p.assinatura_id=s.assinatura_id
left join obrix_admin_hml.comprovantes_boleto c on c.solicitacao_id=s.id order by l.criado_em desc,l.id
$$;

create function public.obrix_hml_boleto_comprovante(p_id uuid,p_referencia text,p_centavos integer,p_pdf text) returns text
language plpgsql security definer set search_path='' as $$
declare s public.obrix_solicitacoes_assinatura%rowtype; r jsonb; b bytea; hash text; ref text:=upper(trim(p_referencia)); c obrix_admin_hml.comprovantes_boleto%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict s from public.obrix_solicitacoes_assinatura where id=p_id and tipo='reembolso' for update;
 if coalesce(ref,'') !~ '^[A-Z0-9][A-Z0-9._/-]{5,99}$' or p_pdf is null or length(p_pdf)>1398104 then raise exception 'Referência ou arquivo inválido'; end if;
 b:=decode(p_pdf,'base64');
 if octet_length(b) not between 8 and 1048576 or substring(b from 1 for 5)<>convert_to('%PDF-','UTF8') then raise exception 'PDF inválido'; end if;
 hash:=encode(sha256(b),'hex');
 select * into c from obrix_admin_hml.comprovantes_boleto where solicitacao_id=s.id;
 if found then
   if c.sha256=hash and c.referencia=ref and c.centavos=p_centavos then return hash; end if;
   raise exception 'Comprovante já registrado'; end if;
 r:=public.obrix_hml_preparar_reembolso_cobranca(p_id);
 if r->>'procedimento' is distinct from 'devolucao_acordada_com_cliente' or (r->>'centavos')::int is distinct from p_centavos then raise exception 'Método ou valor divergente'; end if;
 insert into obrix_admin_hml.comprovantes_boleto(solicitacao_id,pagamento_id,referencia,centavos,arquivo,sha256,operador_id) values(p_id,s.pagamento_id,ref,p_centavos,b,hash,auth.uid());
 return hash;
end $$;

create function public.obrix_hml_boleto_ler_comprovante(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare c obrix_admin_hml.comprovantes_boleto%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict c from obrix_admin_hml.comprovantes_boleto where solicitacao_id=p_id;
 return jsonb_build_object('pdf',encode(c.arquivo,'base64'),'referencia',c.referencia,'centavos',c.centavos,'sha256',c.sha256,'conciliado_em',c.conciliado_em);
end $$;

create function public.obrix_hml_boleto_conciliar(p_id uuid,p_referencia_extrato text,p_centavos_extrato integer) returns text
language plpgsql security definer set search_path='' as $$
declare s public.obrix_solicitacoes_assinatura%rowtype; c obrix_admin_hml.comprovantes_boleto%rowtype; p public.pagamentos_assinatura%rowtype;
begin
 if not obrix_admin_hml.autorizado() then raise exception 'Acesso administrativo negado' using errcode='42501'; end if;
 select * into strict s from public.obrix_solicitacoes_assinatura where id=p_id and tipo='reembolso' for update;
 select * into strict c from obrix_admin_hml.comprovantes_boleto where solicitacao_id=p_id and pagamento_id=s.pagamento_id for update;
 if c.referencia is distinct from upper(trim(p_referencia_extrato)) or c.centavos is distinct from p_centavos_extrato then raise exception 'Extrato divergente'; end if;
 if c.conciliado_em is not null then return 'conciliado'; end if;
 perform public.obrix_hml_preparar_reembolso_cobranca(p_id);
 select * into strict p from public.pagamentos_assinatura where id=c.pagamento_id and metodo='boleto' and empresa_id=s.empresa_id and assinatura_id=s.assinatura_id for update;
 perform private.obrix_hml_recalcular_apos_reversao(p);
 update public.pagamentos_assinatura set status='reembolsado',atualizado_em=now() where id=p.id;
 update obrix_admin_hml.comprovantes_boleto set conciliado_em=now(),conciliado_por=auth.uid() where solicitacao_id=p_id;
 update public.obrix_solicitacoes_assinatura set status='concluida' where id=p_id;
 insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(p_id,auth.uid(),'em_analise','concluida','Conciliação administrativa de boleto por comprovante e conferência do extrato na homologação.');
 return 'conciliado';
end $$;
revoke all on function public.obrix_hml_admin_listar_v2(),public.obrix_hml_boleto_comprovante(uuid,text,integer,text),public.obrix_hml_boleto_ler_comprovante(uuid),public.obrix_hml_boleto_conciliar(uuid,text,integer) from public,anon;
grant execute on function public.obrix_hml_admin_listar_v2(),public.obrix_hml_boleto_comprovante(uuid,text,integer,text),public.obrix_hml_boleto_ler_comprovante(uuid),public.obrix_hml_boleto_conciliar(uuid,text,integer) to authenticated;