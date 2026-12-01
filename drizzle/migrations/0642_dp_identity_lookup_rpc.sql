-- 0642 — Reconciliação DP por CPF-HMAC com autorização exclusiva e auditoria mínima.
-- CPF existe somente como argumento transitório; nunca é persistido ou auditado.

CREATE TABLE public.dp_identity_lookup_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_user_id uuid NOT NULL,
  actor_engagement_id uuid REFERENCES public.institutional_engagements(id),
  actor_principal_id uuid REFERENCES public.institutional_sector_principals(id),
  outcome text NOT NULL CHECK (outcome IN ('entrada-invalida','nao-encontrado','conflito','encontrado')),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CONSTRAINT dp_identity_lookup_events_actor_xor
    CHECK (pg_catalog.num_nonnulls(actor_engagement_id,actor_principal_id)=1)
);
COMMENT ON TABLE public.dp_identity_lookup_events IS
  'Auditoria mínima e append-only da reconciliação DP. Não armazena CPF, HMAC, nome ou valor pesquisado.';
CREATE INDEX dp_identity_lookup_events_actor_time_idx
  ON public.dp_identity_lookup_events(actor_user_id,created_at DESC);
ALTER TABLE public.dp_identity_lookup_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dp_identity_lookup_events FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER dp_identity_lookup_events_immutable
  BEFORE UPDATE OR DELETE ON public.dp_identity_lookup_events
  FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

CREATE OR REPLACE FUNCTION public.dp_lookup_person_by_cpf(_cpf text)
RETURNS TABLE(outcome text,person_id uuid,display_name text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $fn$
DECLARE
  v_cpf text := pg_catalog.regexp_replace(coalesce(_cpf,''),'[^0-9]','','g');
  v_engagement uuid;
  v_principal uuid;
  v_person_ids uuid[];
  v_outcome text;
  v_name text;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'session:required'; END IF;

  -- Human actors must hold the explicit DP capability at network scope.
  SELECT c.engagement_id INTO v_engagement
  FROM public.effective_scope_capabilities(CURRENT_DATE) c
  WHERE c.capability_id='gerir-importacao-de-servidores-dp'
    AND c.scope_level='rede'
    AND c.engagement_id IS NOT NULL
    AND c.policy_id IS NOT NULL
  ORDER BY c.policy_version DESC,c.engagement_id
  LIMIT 1;

  IF v_engagement IS NULL THEN
    -- Sector accounts are accepted only when their own principal is the
    -- Administration General station and its current rules grant this capability.
    v_principal := public.current_principal_id(CURRENT_DATE);
    IF v_principal IS NULL OR NOT EXISTS (
      SELECT 1
      FROM public.institutional_sector_principals p
      JOIN public.sector_station_grants(CURRENT_DATE) g
        ON g.principal_id=p.id
       AND g.capability_id='gerir-importacao-de-servidores-dp'
       AND g.scope_level='rede'
      WHERE p.id=v_principal
        AND p.station_code='administracao_geral'
        AND p.scope_kind='network'
    ) THEN
      RAISE EXCEPTION 'dp-lookup:capability-required';
    END IF;
  END IF;

  -- Serialize per user so concurrent requests cannot bypass the rolling limit.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtext('dp-identity-lookup:'||auth.uid()::text)
  );
  IF (
    SELECT count(*)
    FROM public.dp_identity_lookup_events e
    WHERE e.actor_user_id=auth.uid()
      AND e.created_at>clock_timestamp()-interval '10 minutes'
  )>=20 THEN
    RAISE EXCEPTION 'dp-lookup:rate-limited';
  END IF;

  IF NOT public.technical_cpf_valid(v_cpf) THEN
    v_outcome:='entrada-invalida';
  ELSE
    SELECT pg_catalog.array_agg(DISTINCT i.person_id ORDER BY i.person_id)
      INTO v_person_ids
    FROM public.institutional_person_identifiers i
    WHERE i.identifier_kind='cpf-hmac'
      AND i.value=public.technical_cpf_hmac(v_cpf);

    v_outcome:=CASE
      WHEN v_person_ids IS NULL THEN 'nao-encontrado'
      WHEN pg_catalog.cardinality(v_person_ids)>1 THEN 'conflito'
      ELSE 'encontrado'
    END;
  END IF;

  INSERT INTO public.dp_identity_lookup_events(
    actor_user_id,actor_engagement_id,actor_principal_id,outcome
  ) VALUES (
    auth.uid(),v_engagement,v_principal,v_outcome
  );

  IF v_outcome='encontrado' THEN
    SELECT p.display_name INTO v_name
    FROM public.institutional_persons p
    WHERE p.id=v_person_ids[1]
      AND p.actor_nature='pessoa-natural';
    IF v_name IS NULL THEN
      -- An identifier attached to a non-natural/missing person is not a safe match.
      UPDATE public.dp_identity_lookup_events
      SET outcome='conflito'
      WHERE id=(
        SELECT e.id FROM public.dp_identity_lookup_events e
        WHERE e.actor_user_id=auth.uid()
        ORDER BY e.created_at DESC,e.id DESC LIMIT 1
      );
      RAISE EXCEPTION 'dp-lookup:canonical-person-invalid';
    END IF;
    RETURN QUERY SELECT 'encontrado'::text,v_person_ids[1],v_name;
  ELSE
    RETURN QUERY SELECT v_outcome,NULL::uuid,NULL::text;
  END IF;
END
$fn$;

REVOKE ALL ON FUNCTION public.dp_lookup_person_by_cpf(text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.dp_lookup_person_by_cpf(text) TO authenticated;
COMMENT ON FUNCTION public.dp_lookup_person_by_cpf(text) IS
  'Consulta DP read-only: valida CPF, calcula HMAC no servidor, aplica capacidade exclusiva e limite de 20 consultas/10 min por usuário; nunca persiste o identificador.';
