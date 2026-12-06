create table public.obrix_solicitacoes_assinatura (
id uuid primary key default gen_random_uuid(),
user_id uuid not null references auth.users(id) on delete cascade,
empresa_id uuid not null,
assinatura_id uuid not null references public.assinaturas(id),
pagamento_id uuid references public.pagamentos_assinatura(id),
tipo text not null check(tipo in ('cancelamento','reembolso')),
status text not null default 'recebida' check(status in ('recebida','em_analise','concluida','indeferida')),
criado_em timestamptz not null default now(),
check ((tipo='cancelamento' and pagamento_id is null) or (tipo='reembolso' and pagamento_id is not null))
);
create unique index obrix_solic_cancel_unico on public.obrix_solicitacoes_assinatura(assinatura_id) where tipo='cancelamento' and status in ('recebida','em_analise');
create unique index obrix_solic_reembolso_unico on public.obrix_solicitacoes_assinatura(pagamento_id) where tipo='reembolso' and status in ('recebida','em_analise','concluida');
alter table public.obrix_solicitacoes_assinatura enable row level security;
revoke all on public.obrix_solicitacoes_assinatura from public, anon, authenticated;
grant select on public.obrix_solicitacoes_assinatura to authenticated;
grant insert(user_id,empresa_id,assinatura_id,pagamento_id,tipo) on public.obrix_solicitacoes_assinatura to authenticated;
create policy obrix_solic_leitura on public.obrix_solicitacoes_assinatura for select to authenticated using(user_id=(select auth.uid()));
create policy obrix_solic_insercao on public.obrix_solicitacoes_assinatura for insert to authenticated with check(
user_id=(select auth.uid()) and exists(select 1 from public.perfis p where p.id=(select auth.uid()) and p.empresa_id=obrix_solicitacoes_assinatura.empresa_id and p.papel='proprietario')
and exists(select 1 from public.assinaturas a where a.id=obrix_solicitacoes_assinatura.assinatura_id and a.empresa_id=obrix_solicitacoes_assinatura.empresa_id and a.plano in ('mensal','anual'))
and (tipo='cancelamento' or exists(select 1 from public.pagamentos_assinatura pg where pg.id=obrix_solicitacoes_assinatura.pagamento_id and pg.empresa_id=obrix_solicitacoes_assinatura.empresa_id and pg.assinatura_id=obrix_solicitacoes_assinatura.assinatura_id and pg.status='aprovado' and pg.aplicado_em is not null and pg.revertido_em is null))
);
