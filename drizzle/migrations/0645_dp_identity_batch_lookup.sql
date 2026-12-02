-- 0645 — Consulta DP em lote por CPF-HMAC, para a reconciliação da planilha do administrador.
-- Incremental sobre 0642 e 0644: não altera as funções já integradas.
-- Não armazena CPF, HMAC, nome nem a planilha. Cada evento guarda somente a categoria do resultado.
--
-- Decisões:
-- 1. A função recebe um array de CPFs apenas em memória e devolve, para cada posição, o resultado
--    (ordinal, outcome, person_id, display_name). Nenhum CPF é persistido.
-- 2. Mesma autorização da consulta individual: capacidade exclusiva em escopo de rede, humano ou
--    principal setorial da Administração Geral. Sem autorização, uma única negativa é retornada.
-- 3. Limites próprios de lote, separados da consulta individual (coluna lookup_kind):
--    até 500 CPFs por chamada; até 5000 CPFs consultados por usuário em 10 minutos;
--    até 50 negativas de lote por usuário em 10 minutos.
-- 4. Entrada estrita por posição: CPF fora do padrão ou sem módulo 11 vira entrada-invalida,
--    sem cálculo de HMAC, e a posição é preservada para a reconciliação.
-- 5. Pré-condição: 0644 aplicada. Ordem de aplicação é a ordem de `when` do journal.

DO $preflight$
BEGIN
  IF to_regclass('public.dp_identity_lookup_events') IS NULL
     OR to_regprocedure('public.dp_lookup_person_by_cpf(text)') IS NULL THEN
    RAISE EXCEPTION 'dp-batch-lookup:0644-missing';
  END IF;
END
$preflight$;

ALTER TABLE public.dp_identity_lookup_events
  ADD COLUMN lookup_kind text NOT NULL DEFAULT 'individual',
  ADD CONSTRAINT dp_identity_lookup_events_kind_check CHECK (lookup_kind IN ('individual','lote'));

COMMENT ON COLUMN public.dp_identity_lookup_events.lookup_kind IS
  'Origem da consulta: individual (dp_lookup_person_by_cpf) ou lote (dp_lookup_persons_by_cpf_batch). Nunca contém dado pessoal.';

CREATE FUNCTION public.dp_lookup_persons_by_cpf_batch(_cpfs text[])
RETURNS TABLE(ordinal integer, outcome text, denial_reason text, person_id uuid, display_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $fn$
DECLARE
  v_actor uuid := auth.uid();
  v_engagement uuid;
  v_principal uuid;
  v_authorized boolean := false;
  v_size integer;
  v_granted integer;
  v_denied integer;
  v_reason text;
  v_i integer;
  v_raw text;
  v_cpf text;
  v_person_ids uuid[];
  v_outcome text;
  v_name text;
  v_person uuid;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'session:required'; END IF;

  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext('dp-identity-lookup:' || v_actor::text)
  );

  SELECT c.engagement_id INTO v_engagement
  FROM public.effective_scope_capabilities(CURRENT_DATE) c
  WHERE c.capability_id = 'gerir-importacao-de-servidores-dp'
    AND c.scope_level = 'rede'
    AND c.engagement_id IS NOT NULL
    AND c.policy_id IS NOT NULL
  ORDER BY c.policy_version DESC, c.engagement_id
  LIMIT 1;

  v_principal := public.current_principal_id(CURRENT_DATE);
  IF v_principal IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.institutional_sector_principals p WHERE p.id = v_principal
  ) THEN
    v_principal := NULL;
  END IF;

  IF v_engagement IS NOT NULL THEN
    v_authorized := true;
    v_principal := NULL;
  ELSIF v_principal IS NOT NULL AND EXISTS (
    SELECT 1
    FROM public.institutional_sector_principals p
    JOIN public.sector_station_grants(CURRENT_DATE) g
      ON g.principal_id = p.id
     AND g.capability_id = 'gerir-importacao-de-servidores-dp'
     AND g.scope_level = 'rede'
    WHERE p.id = v_principal
      AND p.station_code = 'administracao_geral'
      AND p.scope_kind = 'network'
  ) THEN
    v_authorized := true;
  END IF;

  v_size := COALESCE(pg_catalog.cardinality(_cpfs), 0);

  SELECT COALESCE(sum(CASE WHEN e.outcome <> 'negada' THEN 1 ELSE 0 END), 0)::integer,
         count(*) FILTER (WHERE e.outcome = 'negada')
    INTO v_granted, v_denied
  FROM public.dp_identity_lookup_events e
  WHERE e.actor_user_id = v_actor
    AND e.lookup_kind = 'lote'
    AND e.created_at > clock_timestamp() - interval '10 minutes';

  v_reason := CASE
    WHEN NOT v_authorized THEN 'capacidade-insuficiente'
    WHEN v_size < 1 OR v_size > 500 THEN 'limite-excedido'
    WHEN v_granted + v_size > 5000 THEN 'limite-excedido'
    ELSE NULL
  END;

  IF v_reason IS NOT NULL THEN
    IF v_denied < 50 THEN
      INSERT INTO public.dp_identity_lookup_events(
        actor_user_id, actor_engagement_id, actor_principal_id, outcome, denial_reason, lookup_kind
      ) VALUES (
        v_actor, v_engagement, v_principal, 'negada', v_reason, 'lote'
      );
    END IF;
    RETURN QUERY SELECT 0, 'negada'::text, v_reason, NULL::uuid, NULL::text;
    RETURN;
  END IF;

  FOR v_i IN 1..v_size LOOP
    v_raw := _cpfs[v_i];
    v_person := NULL;
    v_name := NULL;

    IF v_raw IS NULL OR length(v_raw) > 32 OR v_raw !~ '^[0-9. -]*$' THEN
      v_outcome := 'entrada-invalida';
    ELSE
      v_cpf := regexp_replace(v_raw, '[^0-9]', '', 'g');
      IF NOT public.technical_cpf_valid(v_cpf) THEN
        v_outcome := 'entrada-invalida';
      ELSE
        SELECT pg_catalog.array_agg(DISTINCT i.person_id ORDER BY i.person_id)
          INTO v_person_ids
        FROM public.institutional_person_identifiers i
        WHERE i.identifier_kind = 'cpf-hmac'
          AND i.value = public.technical_cpf_hmac(v_cpf);

        v_outcome := CASE
          WHEN v_person_ids IS NULL THEN 'nao-encontrado'
          WHEN pg_catalog.cardinality(v_person_ids) > 1 THEN 'conflito'
          ELSE 'encontrado'
        END;
      END IF;
    END IF;

    IF v_outcome = 'encontrado' THEN
      v_person := v_person_ids[1];
      SELECT p.display_name INTO v_name
      FROM public.institutional_persons p
      WHERE p.id = v_person AND p.actor_nature = 'pessoa-natural';
      IF v_name IS NULL THEN
        v_outcome := 'conflito';
        v_person := NULL;
      END IF;
    END IF;

    INSERT INTO public.dp_identity_lookup_events(
      actor_user_id, actor_engagement_id, actor_principal_id, outcome, lookup_kind
    ) VALUES (
      v_actor, v_engagement, v_principal, v_outcome, 'lote'
    );

    RETURN QUERY SELECT v_i, v_outcome, NULL::text, v_person, v_name;
  END LOOP;
END
$fn$;

REVOKE ALL ON FUNCTION public.dp_lookup_persons_by_cpf_batch(text[]) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.dp_lookup_persons_by_cpf_batch(text[]) TO authenticated;
COMMENT ON FUNCTION public.dp_lookup_persons_by_cpf_batch(text[]) IS
  'Consulta DP em lote, somente leitura. Retorna uma linha por posição (ordinal). Limites: 500 por chamada, 5000 por usuário em 10 minutos. Nunca persiste CPF, HMAC, nome ou a entrada.';
