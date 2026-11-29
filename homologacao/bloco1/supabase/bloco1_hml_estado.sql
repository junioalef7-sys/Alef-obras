-- Somente no projeto xavwkfgrnowmusbkbiea. Reversão e conciliação de estado do Bloco 1.
create or replace function private.obrix_hml_reverter_v1(p_id uuid, p_empresa uuid, p_motivo text default null)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_pag public.pagamentos_assinatura%rowtype;
  v_ass public.assinaturas%rowtype;
  v_liq private.obrix_hml_liquidacoes_v1%rowtype;
  v_maior_fim timestamptz;
  v_plano_vigente text;
  v_agora timestamptz := now();
begin
  select * into strict v_pag
  from public.pagamentos_assinatura
  where id = p_id and empresa_id = p_empresa
  for update;

  if v_pag.aplicado_em is null then
    return jsonb_build_object('ok', true, 'sem_periodo_aplicado', true, 'pagamento_id', v_pag.id);
  end if;
  if v_pag.revertido_em is not null then
    return jsonb_build_object('ok', true, 'ja_revertido', true, 'pagamento_id', v_pag.id, 'revertido_em', v_pag.revertido_em);
  end if;

  select * into v_liq from private.obrix_hml_liquidacoes_v1 where pagamento_id = p_id;
  if not found then
    raise exception 'Liquidação Bloco 1 não localizada para reversão';
  end if;

  select * into strict v_ass
  from public.assinaturas
  where id = v_pag.assinatura_id and empresa_id = p_empresa
  for update;

  update public.pagamentos_assinatura
  set revertido_em = v_agora,
      detalhes = coalesce(detalhes, '{}'::jsonb) || jsonb_build_object(
        'reversao_assinatura', jsonb_build_object(
          'em', v_agora,
          'motivo', nullif(trim(coalesce(p_motivo, '')), ''),
          'serie', 'bloco1-hml-v1'
        )
      ),
      atualizado_em = v_agora
  where id = v_pag.id;

  -- Preservação incondicional de assinaturas permanentes, independente de status.
  if v_ass.plano = 'permanente' then
    return jsonb_build_object('ok', true, 'acesso_permanente', true, 'pagamento_id', v_pag.id, 'novo_periodo_fim', null);
  end if;

  -- Considera exclusivamente outros pagamentos aplicados, não revertidos e ainda vigentes (> now()).
  select p.periodo_concedido_fim, p.plano
  into v_maior_fim, v_plano_vigente
  from public.pagamentos_assinatura p
  where p.assinatura_id = v_pag.assinatura_id
    and p.empresa_id = p_empresa
    and p.id <> v_pag.id
    and p.aplicado_em is not null
    and p.revertido_em is null
    and p.status = 'aprovado'
    and p.periodo_concedido_fim is not null
    and p.periodo_concedido_fim > v_agora
  order by p.periodo_concedido_fim desc
  limit 1;

  if v_maior_fim is not null then
    update public.assinaturas
    set plano = coalesce(v_plano_vigente, plano),
        status = 'ativo',
        periodo_fim = v_maior_fim,
        atualizado_em = v_agora
    where id = v_ass.id;
  elsif v_ass.trial_fim is not null and v_agora < v_ass.trial_fim then
    update public.assinaturas
    set plano = 'teste',
        status = 'teste',
        periodo_inicio = null,
        periodo_fim = null,
        provedor_pagamento = null,
        atualizado_em = v_agora
    where id = v_ass.id;
  else
    update public.assinaturas
    set status = 'cancelado',
        periodo_inicio = null,
        periodo_fim = null,
        provedor_pagamento = null,
        atualizado_em = v_agora
    where id = v_ass.id;
  end if;

  return jsonb_build_object(
    'ok', true,
    'ja_revertido', false,
    'pagamento_id', v_pag.id,
    'novo_periodo_fim', v_maior_fim,
    'trial_ainda_valido', (v_ass.trial_fim is not null and v_agora < v_ass.trial_fim)
  );
end;
$$;
revoke all on function private.obrix_hml_reverter_v1(uuid, uuid, text) from public, anon, authenticated;

create or replace function public.obrix_hml_estado_efi_v1(p_id uuid, p_empresa uuid, p_cobranca text, p_estado text)
returns void language plpgsql security definer set search_path='' as $$
declare
  p public.pagamentos_assinatura%rowtype;
  estado_norm text;
  novo text;
begin
  select * into strict p from public.pagamentos_assinatura where id = p_id and empresa_id = p_empresa for update;
  if p.provedor is distinct from 'efi' or p.detalhes->>'serie' is distinct from 'bloco1-hml-v1' or
     p.detalhes->'homologacao_teste' is distinct from 'true'::jsonb or p_cobranca is null or
     p_cobranca is distinct from (case when p.metodo = 'pix' then p.provedor_preferencia_id else p.provedor_pagamento_id end) then
    raise exception 'Cobrança fora do escopo';
  end if;

  estado_norm := lower(trim(coalesce(p_estado, '')));
  novo := case estado_norm
    when 'refunded' then 'reembolsado'
    when 'devolvido' then 'reembolsado'
    when 'contested' then 'estornado'
    when 'canceled' then 'cancelado'
    when 'removida_pelo_usuario_recebedor' then 'cancelado'
    when 'removida_pelo_psp' then 'cancelado'
    when 'expired' then 'expirado'
    when 'unpaid' then 'rejeitado'
    when 'approved' then 'processando'
    when 'identified' then 'processando'
    when 'settled' then 'pendente'
    when 'waiting' then 'pendente'
    when 'ativa' then 'pendente'
    when 'link' then 'pendente'
    when 'new' then 'pendente'
  end;
  if novo is null then raise exception 'Estado desconhecido'; end if;
  if p.revertido_em is not null or p.status in ('reembolsado', 'estornado', 'cancelado') then return; end if;

  if p.aplicado_em is not null then
    if novo not in ('reembolsado', 'estornado', 'cancelado') then return; end if;
    perform private.obrix_hml_reverter_v1(p_id, p_empresa, 'Efí sandbox: ' || estado_norm);
  end if;

  update public.pagamentos_assinatura
  set status = novo, atualizado_em = now()
  where id = p_id and status is distinct from novo;
end;
$$;
revoke all on function public.obrix_hml_estado_efi_v1(uuid, uuid, text, text) from public, anon, authenticated;
grant execute on function public.obrix_hml_estado_efi_v1(uuid, uuid, text, text) to service_role;
