-- 0644 — Auditoria de negativas e endurecimento da consulta DP por CPF-HMAC.
-- Incremental sobre 0642: não altera a migration já integrada.
-- Não armazena CPF, HMAC, nome nem o conteúdo da entrada em nenhum evento.
--
-- Decisões:
-- 1. Negativas voltam como resultado (outcome = 'negada'), e não como exceção: uma exceção
--    desfaz a transação inteira e apagaria o próprio registro de auditoria.
-- 2. session:required continua sendo exceção e não gera evento: sem usuário autenticado
--    não há ator a registrar.
-- 3. A resposta de negativa não depende do CPF informado: a validação e a busca só ocorrem
--    para atores autorizados, então a auditoria não revela se um CPF existe.
-- 4. Teto de auditoria: no máximo 50 negativas por usuário em 10 minutos; acima disso a
--    resposta continua negada, sem novo registro.
-- 5. Entrada estrita: somente dígitos, pontos, hífens e espaços, com no máximo 32 caracteres.
-- Pré-condição: 0643 aplicada antes. A ordem de aplicação é a ordem de `when` do journal.

DO $preflight$
BEGIN
  IF to_regclass('public.dp_identity_lookup_events') IS NULL
     OR to_regprocedure('public.dp_lookup_person_by_cpf(text)') IS NULL THEN
    RAISE EXCEPTION 'dp-lookup-audit:0642-missing';
  END IF;
END
$preflight$;

ALTER TABLE public.dp_identity_lookup_events
  DROP CONSTRAINT dp_identity_lookup_events_outcome_check,
  DROP CONSTRAINT dp_identity_lookup_events_actor_xor;

ALTER TABLE public.dp_identity_lookup_events
  ADD COLUMN denial_reason text,
  ADD CONSTRAINT dp_identity_lookup_events_outcome_check CHECK (
    outcome IN ('entrada-invalida','nao-encontrado','conflito','encontrado','negada')
  ),
  ADD CONSTRAINT dp_identity_lookup_events_actor_xor CHECK (
    (outcome = 'negada' AND pg_catalog.num_nonnulls(actor_engagement_id, actor_principal_id) <= 1)
    OR (outcome <> 'negada' AND pg_catalog.num_nonnulls(actor_engagement_id, actor_principal_id) = 1)
  ),
  ADD CONSTRAINT dp_identity_lookup_events_denial_reason_check CHECK (
    (outcome = 'negada' AND denial_reason IS NOT NULL AND denial_reason IN ('capacidade-insuficiente','limite-excedido'))
    OR (outcome <> 'negada' AND denial_reason IS NULL)
  );

COMMENT ON COLUMN public.dp_identity_lookup_events.denial_reason IS
  'Categoria controlada da negativa: capacidade-insuficiente ou limite-excedido. Nunca contém CPF, HMAC, nome ou entrada.';

-- O tipo de retorno muda (nova coluna denial_reason), por isso a função é recriada.
DROP FUNCTION public.dp_lookup_person_by_cpf(text);

CREATE FUNCTION public.dp_lookup_person_by_cpf(_cpf text)
RETURNS TABLE(outcome text, denial_reason text, person_id uuid, display_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $fn$
DECLARE
  v_actor uuid := auth.uid();
  v_engagement uuid;
  v_principal uuid;
  v_authorized boolean := false;
  v_granted integer;
  v_denied integer;
  v_reason text;
  v_cpf text;
  v_person_ids uuid[];
  v_outcome text;
  v_name text;
BEGIN
  IF v_actor IS NULL THEN RAISE EXCEPTION 'session:required'; END IF;

  -- Serializa por usuário: contagem e inserção de auditoria não se atropelam.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext('dp-identity-lookup:' || v_actor::text)
  );

  -- Autorização humana: capacidade exclusiva em escopo de rede.
  SELECT c.engagement_id INTO v_engagement
  FROM public.effective_scope_capabilities(CURRENT_DATE) c
  WHERE c.capability_id = 'gerir-importacao-de-servidores-dp'
    AND c.scope_level = 'rede'
    AND c.engagement_id IS NOT NULL
    AND c.policy_id IS NOT NULL
  ORDER BY c.policy_version DESC, c.engagement_id
  LIMIT 1;

  -- Principal setorial atual, quando existir (usado na auditoria, mesmo que negado).
  v_principal := public.current_principal_id(CURRENT_DATE);
  IF v_principal IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.institutional_sector_principals p WHERE p.id = v_principal
  ) THEN
    v_principal := NULL;
  END IF;

  IF v_engagement IS NOT NULL THEN
    v_authorized := true;
    v_principal := NULL; -- ator humano é identificado pelo engagement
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

  -- Contagens da janela de 10 minutos, separadas entre negativas e consultas concedidas.
  SELECT count(*) FILTER (WHERE e.outcome = 'negada'),
         count(*) FILTER (WHERE e.outcome <> 'negada')
    INTO v_denied, v_granted
  FROM public.dp_identity_lookup_events e
  WHERE e.actor_user_id = v_actor
    AND e.created_at > clock_timestamp() - interval '10 minutes';

  v_reason := CASE
    WHEN NOT v_authorized THEN 'capacidade-insuficiente'
    WHEN v_granted >= 20 THEN 'limite-excedido'
    ELSE NULL
  END;

  -- Negativa: nenhuma validação de CPF e nenhuma busca são feitas aqui.
  IF v_reason IS NOT NULL THEN
    IF v_denied < 50 THEN
      INSERT INTO public.dp_identity_lookup_events(
        actor_user_id, actor_engagement_id, actor_principal_id, outcome, denial_reason
      ) VALUES (
        v_actor, v_engagement, v_principal, 'negada', v_reason
      );
    END IF;
    RETURN QUERY SELECT 'negada'::text, v_reason, NULL::uuid, NULL::text;
    RETURN;
  END IF;

  -- Entrada estrita: nulo, acima de 32 caracteres ou com qualquer caractere fora de
  -- dígitos, pontos, hífens e espaços é inválida, sem cálculo de HMAC.
  IF _cpf IS NULL OR length(_cpf) > 32 OR _cpf !~ '^[0-9. -]*$' THEN
    v_outcome := 'entrada-invalida';
  ELSE
    v_cpf := regexp_replace(_cpf, '[^0-9]', '', 'g');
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
    SELECT p.display_name INTO v_name
    FROM public.institutional_persons p
    WHERE p.id = v_person_ids[1]
      AND p.actor_nature = 'pessoa-natural';
    IF v_name IS NULL THEN v_outcome := 'conflito'; END IF;
  END IF;

  INSERT INTO public.dp_identity_lookup_events(
    actor_user_id, actor_engagement_id, actor_principal_id, outcome
  ) VALUES (
    v_actor, v_engagement, v_principal, v_outcome
  );

  IF v_outcome = 'encontrado' THEN
    RETURN QUERY SELECT 'encontrado'::text, NULL::text, v_person_ids[1], v_name;
  ELSE
    RETURN QUERY SELECT v_outcome, NULL::text, NULL::uuid, NULL::text;
  END IF;
END
$fn$;

REVOKE ALL ON FUNCTION public.dp_lookup_person_by_cpf(text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.dp_lookup_person_by_cpf(text) TO authenticated;
COMMENT ON FUNCTION public.dp_lookup_person_by_cpf(text) IS
  'Consulta DP read-only. Negativas retornam outcome negada com denial_reason e são auditadas sem dados pessoais. Limite de 20 consultas concedidas por usuário em 10 minutos; entrada estrita; nunca persiste o identificador consultado.';
