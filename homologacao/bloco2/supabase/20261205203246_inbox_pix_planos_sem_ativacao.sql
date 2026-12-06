-- Atualização incremental da inbox do sandbox. Preserva ACL, deduplicação e registro sem liquidação.
do $g$ begin if (select md5(prosrc) from pg_proc where oid='public.obrix_hml_inbox_pix_receber(text,text,numeric)'::regprocedure) <> '16b6247bf2d75cad6b614c24b33d6803' then raise exception 'A inbox Pix mudou desde a revisão'; end if; end $g$;
CREATE OR REPLACE FUNCTION public.obrix_hml_inbox_pix_receber(p_txid text, p_end_to_end_id text, p_valor numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_new uuid;
  v_event text;
  v_previous jsonb;
BEGIN
  -- JWT service_role devidamente validado pelo gateway Supabase.
  IF auth.role() IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'Somente o servico autenticado pode registrar eventos Pix de homologacao.';
  END IF;
  IF p_txid ~ '^obrixhml[0-9a-f]{27}$' THEN
    IF p_valor IS DISTINCT FROM 1.00 OR p_end_to_end_id IS NULL OR p_end_to_end_id !~ '^[a-zA-Z0-9]{16,40}$' THEN
      RAISE EXCEPTION 'Ensaio Pix divergente';
    END IF;
  ELSIF p_txid ~ '^obrix[0-9a-f]{30}$' THEN
    IF p_valor IS NULL OR p_valor NOT IN (39.90,399.00) OR p_end_to_end_id IS NULL OR p_end_to_end_id !~ '^E[a-zA-Z0-9]{31}$'
       OR NOT EXISTS (SELECT 1 FROM public.pagamentos_assinatura p WHERE p.provedor='efi' AND p.metodo='pix' AND p.moeda='BRL'
         AND p.valor=p_valor AND p.provedor_preferencia_id=p_txid
         AND p.detalhes @> '{"serie":"bloco1-hml-v1","homologacao_teste":true}'
         AND NOT private.obrix_hml_eh_simulado(p.detalhes)) THEN
      RAISE EXCEPTION 'Evento Pix sem cobrança HML correspondente';
    END IF;
  ELSE
    RAISE EXCEPTION 'TXID fora da homologação';
  END IF;
  v_event := 'pix:' || p_end_to_end_id;
  INSERT INTO private.pagamento_eventos (
    provedor, evento_id, tipo, payload
  ) VALUES (
    'efi_pix_hml', v_event, 'pix_recebido_nao_conciliado',
    jsonb_build_object(
      'txid', p_txid,
      'e2e', p_end_to_end_id,
      'valor', p_valor,
      'simulado', true,
      'verificacao_provedor', 'pendente',
      'ativar_assinatura', false
    )
  )
  ON CONFLICT (provedor,evento_id) DO NOTHING
  RETURNING id INTO v_new;

  IF v_new IS NULL THEN
    SELECT payload INTO v_previous
      FROM private.pagamento_eventos
      WHERE provedor='efi_pix_hml' AND evento_id=v_event;
    IF v_previous IS NULL
       OR v_previous->>'txid' IS DISTINCT FROM p_txid
       OR (v_previous->>'valor')::numeric IS DISTINCT FROM p_valor
    THEN
      RAISE EXCEPTION 'Evento duplicado com dados divergentes.';
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'ok',true,
    'inserido',v_new IS NOT NULL,
    'estado','recebido_sem_confirmacao_financeira',
    'assinatura_ativada',false
  );
END;
$function$;
