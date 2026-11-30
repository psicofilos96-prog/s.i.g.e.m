-- 0637 — Associação direta pessoa↔unidade, sem aprovação do DP.
-- DP é fonte externa. Este vínculo administrativo não cria nem altera matrícula,
-- contrato, cargo, lotação oficial, exercício, regência ou permissão.

CREATE TABLE public.school_staff_person_link_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  logical_id uuid NOT NULL,
  version integer NOT NULL CHECK (version >= 1),
  supersedes_id uuid REFERENCES public.school_staff_person_link_events(id),
  school_id text NOT NULL REFERENCES public.institutional_schools(id),
  person_id uuid NOT NULL REFERENCES public.institutional_persons(id),
  active boolean NOT NULL,
  valid_from date NOT NULL DEFAULT current_date,
  reason text,
  author_user_id uuid NOT NULL,
  author_person_id uuid,
  authorizing_engagement_id uuid REFERENCES public.institutional_engagements(id),
  authorizing_principal_id uuid REFERENCES public.institutional_sector_principals(id),
  authorizing_sector_rules_version integer,
  capability_policy_id uuid REFERENCES public.capability_policies(id),
  capability_policy_version integer,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (logical_id, version),
  CHECK (
    (authorizing_engagement_id IS NOT NULL AND authorizing_principal_id IS NULL AND capability_policy_id IS NOT NULL)
    OR
    (authorizing_engagement_id IS NULL AND authorizing_principal_id IS NOT NULL AND authorizing_sector_rules_version IS NOT NULL)
  )
);
CREATE INDEX school_staff_person_link_events_school_person_idx
  ON public.school_staff_person_link_events(school_id, person_id, recorded_at DESC);
CREATE INDEX school_staff_person_link_events_logical_version_idx
  ON public.school_staff_person_link_events(logical_id, version DESC);
COMMENT ON TABLE public.school_staff_person_link_events IS
  'Histórico append-only de associação administrativa pessoa-unidade. Não substitui professional_functional_links nem professional_postings.';
ALTER TABLE public.school_staff_person_link_events ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.school_staff_person_link_events TO authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.school_staff_person_link_events FROM anon, authenticated, service_role;
CREATE POLICY school_staff_person_link_events_read
  ON public.school_staff_person_link_events FOR SELECT TO authenticated
  USING (
    public.has_school_capability('consultar-quadro-profissional-da-escola', school_id)
    OR public.has_school_capability('vincular-servidor-a-unidade', school_id)
    OR public.has_network_capability('localizar-servidor-por-identificador')
  );
CREATE TRIGGER school_staff_person_link_events_immutable
  BEFORE UPDATE OR DELETE ON public.school_staff_person_link_events
  FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

CREATE OR REPLACE FUNCTION public.locate_professional_exact(_school text,_kind text,_value text)
RETURNS TABLE(outcome text,person_id uuid,display_name text,functional_link_logical_ids uuid[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v text := pg_catalog.regexp_replace(coalesce(_value,''),'[^0-9]','','g');
  pids uuid[];
  o text;
  links uuid[];
BEGIN
  IF auth.uid() IS NULL OR (public.s_current_person() IS NULL AND public.current_principal_id(current_date) IS NULL) THEN
    RAISE EXCEPTION 'session:principal-required';
  END IF;
  IF NOT (
    public.has_school_capability('localizar-servidor-por-identificador',_school)
    OR public.has_network_capability('localizar-servidor-por-identificador')
  ) THEN RAISE EXCEPTION 'lookup:capability-missing'; END IF;
  PERFORM public.s_lookup_guard('localizar-servidor',_school,_kind);
  IF _kind='cpf' THEN
    IF NOT public.technical_cpf_valid(v) THEN o:='entrada-invalida';
    ELSE
      SELECT pg_catalog.array_agg(DISTINCT i.person_id) INTO pids
      FROM public.institutional_person_identifiers i
      WHERE i.identifier_kind='cpf-hmac' AND i.value=public.technical_cpf_hmac(v);
    END IF;
  ELSIF _kind='matricula' THEN
    IF pg_catalog.btrim(_value)='' OR pg_catalog.length(_value)>40 THEN o:='entrada-invalida';
    ELSE
      SELECT pg_catalog.array_agg(DISTINCT l.person_id) INTO pids
      FROM public.professional_functional_links l
      WHERE l.functional_registration=pg_catalog.btrim(_value);
    END IF;
  ELSIF _kind='qp-mec' THEN
    IF pg_catalog.btrim(_value)='' OR pg_catalog.length(_value)>40 THEN o:='entrada-invalida';
    ELSE
      SELECT pg_catalog.array_agg(DISTINCT i.person_id) INTO pids
      FROM public.institutional_person_identifiers i
      WHERE i.identifier_kind='qp-mec' AND i.value=pg_catalog.btrim(_value);
    END IF;
  ELSE o:='entrada-invalida'; END IF;
  IF o IS NULL THEN
    o:=CASE WHEN pids IS NULL THEN 'nao-encontrado'
      WHEN pg_catalog.cardinality(pids)>1 THEN 'conflito' ELSE 'encontrado' END;
  END IF;
  INSERT INTO public.exact_lookup_events(user_id,purpose,school_id,identifier_kind,outcome)
  VALUES(auth.uid(),'localizar-servidor',_school,coalesce(_kind,'?'),o);
  IF o<>'encontrado' THEN
    RETURN QUERY SELECT o,NULL::uuid,NULL::text,NULL::uuid[];
    RETURN;
  END IF;
  SELECT pg_catalog.array_agg(DISTINCT l.logical_id) INTO links
  FROM public.professional_functional_links l WHERE l.person_id=pids[1];
  RETURN QUERY
    SELECT 'encontrado'::text,p.id,p.display_name,links
    FROM public.institutional_persons p WHERE p.id=pids[1];
END $$;
REVOKE ALL ON FUNCTION public.locate_professional_exact(text,text,text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.locate_professional_exact(text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.record_school_staff_person_link(
  _school text,
  _cpf text,
  _display_name text,
  _active boolean DEFAULT true,
  _valid_from date DEFAULT current_date,
  _reason text DEFAULT NULL
)
RETURNS TABLE(event_id uuid,person_id uuid,display_name text,person_reused boolean,link_active boolean,link_version integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  c text := pg_catalog.regexp_replace(coalesce(_cpf,''),'[^0-9]','','g');
  h text;
  pid uuid;
  pname text;
  reused boolean := false;
  logical uuid;
  current_event record;
  grant_record record;
  authorizing_principal uuid;
  sector_rules_version integer;
  new_id uuid;
  next_version integer := 1;
  person_ids uuid[];
BEGIN
  IF auth.uid() IS NULL OR (public.s_current_person() IS NULL AND public.current_principal_id(current_date) IS NULL) THEN
    RAISE EXCEPTION 'session:principal-required';
  END IF;
  IF _active IS NULL THEN RAISE EXCEPTION 'staff:active-required'; END IF;
  IF NOT (
    public.has_network_capability('vincular-servidor-a-unidade')
    OR public.has_school_capability('vincular-servidor-a-unidade',_school)
  ) THEN RAISE EXCEPTION 'staff:capability-missing'; END IF;
  SELECT c.engagement_id,c.policy_id,c.policy_version INTO grant_record
  FROM public.effective_scope_capabilities(current_date) c
  WHERE c.capability_id='vincular-servidor-a-unidade'
    AND (c.scope_level='rede' OR (c.scope_level='escola' AND c.school_id=_school))
  ORDER BY CASE WHEN c.engagement_id IS NOT NULL THEN 0 ELSE 1 END,
           CASE WHEN c.scope_level='escola' AND c.school_id=_school THEN 0 ELSE 1 END
  LIMIT 1;
  IF grant_record.engagement_id IS NULL THEN
    authorizing_principal := public.current_principal_id(current_date);
    SELECT g.rules_version INTO sector_rules_version
    FROM public.sector_station_grants(current_date) g
    WHERE g.principal_id=authorizing_principal
      AND g.capability_id='vincular-servidor-a-unidade'
      AND (g.scope_level='rede' OR (g.scope_level='escola' AND g.school_id=_school))
    ORDER BY CASE WHEN g.scope_level='escola' AND g.school_id=_school THEN 0 ELSE 1 END
    LIMIT 1;
    IF authorizing_principal IS NULL OR sector_rules_version IS NULL THEN
      RAISE EXCEPTION 'staff:capability-missing';
    END IF;
  ELSIF grant_record.policy_id IS NULL THEN
    RAISE EXCEPTION 'staff:policy-snapshot-missing';
  ELSIF public.s_current_person() IS NULL THEN
    RAISE EXCEPTION 'session:person-required-for-engagement';
  END IF;
  IF NOT public.technical_cpf_valid(c) THEN RAISE EXCEPTION 'staff:cpf-invalid'; END IF;
  IF NOT _active AND coalesce(pg_catalog.btrim(_reason),'')='' THEN
    RAISE EXCEPTION 'staff:unlink-reason-required';
  END IF;
  h := public.technical_cpf_hmac(c);
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('person-id:'||h));
  SELECT pg_catalog.array_agg(DISTINCT i.person_id) INTO person_ids
  FROM public.institutional_person_identifiers i
  WHERE i.identifier_kind='cpf-hmac' AND i.value=h;
  IF pg_catalog.cardinality(person_ids)>1 THEN RAISE EXCEPTION 'staff:identity-conflict'; END IF;
  pid := person_ids[1];
  IF pid IS NULL THEN
    IF NOT _active THEN RAISE EXCEPTION 'staff:link-not-found'; END IF;
    IF coalesce(pg_catalog.btrim(_display_name),'')='' THEN RAISE EXCEPTION 'staff:name-required'; END IF;
    INSERT INTO public.institutional_persons(display_name,actor_nature)
    VALUES(pg_catalog.btrim(_display_name),'pessoa-natural') RETURNING id INTO pid;
    INSERT INTO public.institutional_person_identifiers(person_id,identifier_kind,value)
    VALUES(pid,'cpf-hmac',h);
  ELSE
    reused := true;
  END IF;
  SELECT p.display_name INTO pname FROM public.institutional_persons p WHERE p.id=pid;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('school-staff:'||_school||':'||pid::text));
  SELECT e.* INTO current_event FROM public.school_staff_person_link_events e
  WHERE e.school_id=_school AND e.person_id=pid
  ORDER BY e.recorded_at DESC,e.version DESC LIMIT 1;
  IF current_event.id IS NOT NULL THEN
    logical := current_event.logical_id;
    IF current_event.active=_active THEN
      RETURN QUERY SELECT current_event.id,pid,pname,reused,current_event.active,current_event.version;
      RETURN;
    END IF;
    next_version := current_event.version+1;
  ELSE
    IF NOT _active THEN RAISE EXCEPTION 'staff:link-not-found'; END IF;
    logical := pg_catalog.gen_random_uuid();
  END IF;
  INSERT INTO public.school_staff_person_link_events(
    logical_id,version,supersedes_id,school_id,person_id,active,valid_from,reason,
    author_user_id,author_person_id,authorizing_engagement_id,authorizing_principal_id,
    authorizing_sector_rules_version,capability_policy_id,capability_policy_version
  ) VALUES (
    logical,next_version,current_event.id,_school,pid,_active,coalesce(_valid_from,current_date),
    nullif(pg_catalog.btrim(_reason),''),auth.uid(),public.s_current_person(),grant_record.engagement_id,
    authorizing_principal,sector_rules_version,grant_record.policy_id,grant_record.policy_version
  ) RETURNING id INTO new_id;
  RETURN QUERY SELECT new_id,pid,pname,reused,_active,next_version;
END $$;
REVOKE ALL ON FUNCTION public.record_school_staff_person_link(text,text,text,boolean,date,text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.record_school_staff_person_link(text,text,text,boolean,date,text) TO authenticated;

-- O tipo legado DP não pode receber novas atuações no SIGEM.
CREATE OR REPLACE FUNCTION public.reject_legacy_dp_engagement()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  IF NEW.engagement_kind_id='rh-profissionais-da-rede' THEN
    RAISE EXCEPTION 'engagement:legacy-dp-role-disabled';
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.reject_legacy_dp_engagement() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER institutional_engagements_reject_legacy_dp_role
  BEFORE INSERT OR UPDATE OF engagement_kind_id ON public.institutional_engagements
  FOR EACH ROW EXECUTE FUNCTION public.reject_legacy_dp_engagement();
