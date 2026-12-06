-- HML xavwkfgrnowmusbkbiea. Versão base 41e9047a.
-- Recusa substituição em caso de alteração concorrente das funções ou das políticas.
do $pre$
begin
  if md5(pg_get_functiondef('obrix_admin_hml.finalizar_reembolso(uuid)'::regprocedure)) is distinct from '9a87d5777f9580166c8ea5a1c8f28c66'
    or md5(pg_get_functiondef('obrix_admin_hml.planejar_reversao(timestamptz,timestamptz,boolean,tstzrange[])'::regprocedure)) is distinct from '11372235dc0653c0902f02102aef8920'
    or (select md5(string_agg(concat_ws('|',policyname,roles::text,cmd,qual,with_check),E'\n' order by policyname))
        from pg_policies where schemaname='public' and tablename='obrix_solicitacoes_assinatura') is distinct from 'be60624fc9ffb63f660285065aa69d28'
  then raise exception 'Definições de homologação divergentes da base conferida'; end if;
end $pre$;

-- O corpo SQL pré-resolvido usa a regra canônica sem abrir o esquema private para o serviço.
create function obrix_admin_hml.simulacao_legada(p_detalhes jsonb)
returns boolean language sql immutable security invoker set search_path=''
return private.obrix_hml_eh_simulado(p_detalhes);
revoke all on function obrix_admin_hml.simulacao_legada(jsonb) from public, anon, authenticated;
grant execute on function obrix_admin_hml.simulacao_legada(jsonb), private.obrix_hml_eh_simulado(jsonb) to service_role;
grant select (assinatura_id, acesso_ate, registrado_em) on obrix_admin_hml.cancelamentos_programados to service_role;

CREATE OR REPLACE FUNCTION obrix_admin_hml.finalizar_reembolso(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c obrix_admin_hml.confirmacoes_reembolso%rowtype; s public.obrix_solicitacoes_assinatura%rowtype; pg public.pagamentos_assinatura%rowtype; a public.assinaturas%rowtype; d obrix_admin_hml.devolucoes_pix%rowtype; ranges tstzrange[]; limite timestamptz; fim_teste timestamptz; plano_restante text; provedor_restante text; v_resultado jsonb; acao text; ts timestamptz:=now();
begin
select * into c from obrix_admin_hml.confirmacoes_reembolso where solicitacao_id=p_id for update;
if c.solicitacao_id is null then raise exception 'Confirmação financeira ausente'; end if;
if c.finalizado_em is not null then return c.resultado; end if;
select * into s from public.obrix_solicitacoes_assinatura where id=p_id for update;
select * into d from obrix_admin_hml.devolucoes_pix where solicitacao_id=p_id;
if s.tipo is distinct from 'reembolso' or s.status is distinct from 'em_analise' or s.pagamento_id is distinct from c.pagamento_id or d.pagamento_id is distinct from c.pagamento_id or d.devolucao_id is distinct from c.devolucao_id or d.e2eid is distinct from c.e2eid or d.valor is distinct from c.valor then raise exception 'Vínculo de devolução divergente'; end if;
select * into pg from public.pagamentos_assinatura where id=c.pagamento_id and assinatura_id=s.assinatura_id and empresa_id=s.empresa_id for update;
if pg.id is null or pg.provedor<>'efi' or pg.metodo<>'pix' or pg.status<>'aprovado' or pg.valor is distinct from c.valor or pg.provedor_pagamento_id is distinct from c.e2eid or pg.aplicado_em is null or pg.revertido_em is not null or lower(coalesce(pg.detalhes->>'homologacao_teste','false'))<>'true' or obrix_admin_hml.simulacao_legada(pg.detalhes) then raise exception 'Pagamento comercial de ensaio incompatível'; end if;
select * into a from public.assinaturas where id=s.assinatura_id and empresa_id=s.empresa_id for update;
if a.id is null then raise exception 'Assinatura não localizada'; end if;
select coalesce(array_agg(case when x.periodo_concedido_inicio is null or x.periodo_concedido_fim is null or x.periodo_concedido_inicio>=x.periodo_concedido_fim then null else tstzrange(x.periodo_concedido_inicio,x.periodo_concedido_fim,'[)') end),array[]::tstzrange[]) into ranges from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.id<>pg.id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null;
-- Uma renovação válida posterior ao agendamento substitui o limite original.
-- O próprio pagamento revertido não é uma renovação remanescente.
select cp.acesso_ate into limite
from obrix_admin_hml.cancelamentos_programados cp
where cp.assinatura_id = a.id and not exists (
  select 1 from public.pagamentos_assinatura x
  where x.empresa_id = a.empresa_id and x.assinatura_id = a.id and x.id <> pg.id
    and x.aplicado_em > cp.registrado_em and x.revertido_em is null and x.status = 'aprovado'
)
order by cp.registrado_em desc limit 1;
if a.trial_fim > ts and (a.trial_inicio is null or a.trial_inicio <= ts) then
  fim_teste := least(a.trial_fim, limite);
end if;
v_resultado := obrix_admin_hml.planejar_reversao(ts, fim_teste, a.plano = 'permanente', ranges);
if a.plano <> 'permanente' and limite is not null then
  if limite <= ts then
    v_resultado := jsonb_build_object('acao', 'limitar_acesso');
  elsif v_resultado->>'acao' = 'preservar_periodos' then
    if limite <= (v_resultado->>'inicio')::timestamptz then
      v_resultado := jsonb_build_object('acao', case when fim_teste > ts then 'retornar_teste' else 'limitar_acesso' end);
    else
      v_resultado := v_resultado || jsonb_build_object('fim', least(limite, (v_resultado->>'fim')::timestamptz));
    end if;
  end if;
end if;
acao:=v_resultado->>'acao';
if acao='revisao_manual' then return v_resultado; end if;
if acao='preservar_periodos' then
select x.plano,x.provedor into plano_restante,provedor_restante from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.id<>pg.id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null and x.periodo_concedido_inicio <= greatest(ts, (v_resultado->>'inicio')::timestamptz) and x.periodo_concedido_fim > greatest(ts, (v_resultado->>'inicio')::timestamptz) order by x.periodo_concedido_inicio desc,x.id limit 1;
if plano_restante is null then raise exception 'Plano restante não identificado'; end if;
update public.assinaturas set plano=plano_restante,status='ativo',periodo_inicio=(v_resultado->>'inicio')::timestamptz,periodo_fim=(v_resultado->>'fim')::timestamptz,provedor_pagamento=provedor_restante,atualizado_em=ts where id=a.id;
elsif acao='retornar_teste' then update public.assinaturas set plano='teste',status='teste',trial_fim=fim_teste,periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=ts where id=a.id;
elsif acao='limitar_acesso' then update public.assinaturas set status='cancelado',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=ts where id=a.id;
elsif acao<>'preservar_permanente' then raise exception 'Ação desconhecida'; end if;
update public.pagamentos_assinatura set status='reembolsado',revertido_em=ts where id=pg.id;
update public.obrix_solicitacoes_assinatura set status='concluida' where id=s.id;
insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(s.id,d.operador_id,'em_analise','concluida','Confirmação financeira vinculada ao pagamento — homologação');
v_resultado:=v_resultado||jsonb_build_object('solicitacao_id',s.id,'pagamento_id',pg.id,'finalizado',true);
update obrix_admin_hml.confirmacoes_reembolso set finalizado_em=ts,resultado=v_resultado where solicitacao_id=s.id;
return v_resultado;
end $function$;

-- A permissão administrativa de leitura continua em política própria.
alter policy obrix_solic_leitura on public.obrix_solicitacoes_assinatura
to authenticated using (
  exists (select 1 from public.perfis p
          where p.id = (select auth.uid()) and p.papel = 'proprietario'
            and p.empresa_id = obrix_solicitacoes_assinatura.empresa_id)
);

alter policy obrix_solic_insercao on public.obrix_solicitacoes_assinatura
to authenticated with check (
  user_id = (select auth.uid())
  and exists (select 1 from public.perfis p
              where p.id = (select auth.uid()) and p.papel = 'proprietario'
                and p.empresa_id = obrix_solicitacoes_assinatura.empresa_id)
  and exists (select 1 from public.assinaturas a
              where a.id = obrix_solicitacoes_assinatura.assinatura_id
                and a.empresa_id = obrix_solicitacoes_assinatura.empresa_id
                and a.plano in ('mensal', 'anual')
                and (obrix_solicitacoes_assinatura.tipo = 'reembolso' or a.status = 'ativo'))
  and (tipo = 'cancelamento' or (tipo = 'reembolso' and exists (
    select 1 from public.pagamentos_assinatura pg
    where pg.id = obrix_solicitacoes_assinatura.pagamento_id
      and pg.empresa_id = obrix_solicitacoes_assinatura.empresa_id
      and pg.assinatura_id = obrix_solicitacoes_assinatura.assinatura_id
      and pg.status = 'aprovado' and pg.aplicado_em is not null and pg.revertido_em is null
  )))
);

-- Defesa adicional nas quatro tabelas internas com acesso reservado ao proprietário.
alter table obrix_admin_hml.comprovantes_boleto enable row level security;
alter table obrix_admin_hml.pendencias_conciliacao enable row level security;
alter table obrix_admin_hml.reservas_reembolso_cobrancas enable row level security;
alter table private.obrix_hml_pix_devolucoes enable row level security;
