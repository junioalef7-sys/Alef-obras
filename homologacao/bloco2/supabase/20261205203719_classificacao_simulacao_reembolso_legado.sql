-- Preserva o fluxo legado e usa a mesma classificação conservadora que os demais reembolsos.
do $g$ begin if (select md5(prosrc) from pg_proc where oid='obrix_admin_hml.finalizar_reembolso(uuid)'::regprocedure) <> 'd5ec027ddc18ae89f1037d3668422271' then raise exception 'Finalizador legado mudou desde a revisão'; end if; end $g$;
CREATE OR REPLACE FUNCTION obrix_admin_hml.finalizar_reembolso(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare c obrix_admin_hml.confirmacoes_reembolso%rowtype; s public.obrix_solicitacoes_assinatura%rowtype; pg public.pagamentos_assinatura%rowtype; a public.assinaturas%rowtype; d obrix_admin_hml.devolucoes_pix%rowtype; ranges tstzrange[]; plano_restante text; provedor_restante text; v_resultado jsonb; acao text; ts timestamptz:=now();
begin
select * into c from obrix_admin_hml.confirmacoes_reembolso where solicitacao_id=p_id for update;
if c.solicitacao_id is null then raise exception 'Confirmação financeira ausente'; end if;
if c.finalizado_em is not null then return c.resultado; end if;
select * into s from public.obrix_solicitacoes_assinatura where id=p_id for update;
select * into d from obrix_admin_hml.devolucoes_pix where solicitacao_id=p_id;
if s.tipo is distinct from 'reembolso' or s.status is distinct from 'em_analise' or s.pagamento_id is distinct from c.pagamento_id or d.pagamento_id is distinct from c.pagamento_id or d.devolucao_id is distinct from c.devolucao_id or d.e2eid is distinct from c.e2eid or d.valor is distinct from c.valor then raise exception 'Vínculo de devolução divergente'; end if;
select * into pg from public.pagamentos_assinatura where id=c.pagamento_id and assinatura_id=s.assinatura_id and empresa_id=s.empresa_id for update;
if pg.id is null or pg.provedor<>'efi' or pg.metodo<>'pix' or pg.status<>'aprovado' or pg.valor is distinct from c.valor or pg.provedor_pagamento_id is distinct from c.e2eid or pg.aplicado_em is null or pg.revertido_em is not null or lower(coalesce(pg.detalhes->>'homologacao_teste','false'))<>'true' or private.obrix_hml_eh_simulado(pg.detalhes) then raise exception 'Pagamento comercial de ensaio incompatível'; end if;
select * into a from public.assinaturas where id=s.assinatura_id and empresa_id=s.empresa_id for update;
if a.id is null then raise exception 'Assinatura não localizada'; end if;
select coalesce(array_agg(case when x.periodo_concedido_inicio is null or x.periodo_concedido_fim is null or x.periodo_concedido_inicio>=x.periodo_concedido_fim then null else tstzrange(x.periodo_concedido_inicio,x.periodo_concedido_fim,'[)') end),array[]::tstzrange[]) into ranges from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.id<>pg.id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null;
v_resultado:=obrix_admin_hml.planejar_reversao(ts,a.trial_fim,a.plano='permanente' and a.status='ativo',ranges);
acao:=v_resultado->>'acao';
if acao='revisao_manual' then return v_resultado; end if;
if acao='preservar_periodos' then
select x.plano,x.provedor into plano_restante,provedor_restante from public.pagamentos_assinatura x where x.assinatura_id=a.id and x.empresa_id=a.empresa_id and x.id<>pg.id and x.status='aprovado' and x.aplicado_em is not null and x.revertido_em is null and x.periodo_concedido_fim=(v_resultado->>'fim')::timestamptz order by x.aplicado_em desc,x.id limit 1;
if plano_restante is null then raise exception 'Plano restante não identificado'; end if;
update public.assinaturas set plano=plano_restante,status='ativo',periodo_inicio=(v_resultado->>'inicio')::timestamptz,periodo_fim=(v_resultado->>'fim')::timestamptz,provedor_pagamento=provedor_restante,atualizado_em=ts where id=a.id;
elsif acao='retornar_teste' then update public.assinaturas set plano='teste',status='teste',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=ts where id=a.id;
elsif acao='limitar_acesso' then update public.assinaturas set status='cancelado',periodo_inicio=null,periodo_fim=null,provedor_pagamento=null,atualizado_em=ts where id=a.id;
elsif acao<>'preservar_permanente' then raise exception 'Ação desconhecida'; end if;
update public.pagamentos_assinatura set status='reembolsado',revertido_em=ts where id=pg.id;
update public.obrix_solicitacoes_assinatura set status='concluida' where id=s.id;
insert into obrix_admin_hml.decisoes(solicitacao_id,operador_id,anterior,novo,justificativa) values(s.id,d.operador_id,'em_analise','concluida','Confirmação financeira vinculada ao pagamento — homologação');
v_resultado:=v_resultado||jsonb_build_object('solicitacao_id',s.id,'pagamento_id',pg.id,'finalizado',true);
update obrix_admin_hml.confirmacoes_reembolso set finalizado_em=ts,resultado=v_resultado where solicitacao_id=s.id;
return v_resultado;
end $function$;
