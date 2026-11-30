-- 0637 — Busca exata por CPF-HMAC e associação direta pessoa↔unidade.
-- A Secretaria atua no próprio escopo escolar; CIECE e Administração atuam na rede.
-- Esta associação administrativa NÃO cria vínculo funcional, lotação oficial ou regência.
-- Não existe fila de aprovação do DP: o DP é fonte externa, não módulo operacional do SIGEM.

CREATE TABLE public.school_staff_person_link_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  school_id text NOT NULL REFERENCES public.institutional_schools(id),
  person_id uuid NOT NULL REFERENCES public.institutional_persons(id),
  sequence integer NOT NULL CHECK (sequence >= 1),
  event_kind text NOT NULL CHECK (event_kind IN ('associado','desassociado')),
  author_user_id uuid NOT NULL,
  author_person_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (school_id, person_id, sequence)
);
COMMENT ON TABLE public.school_staff_person_link_events IS
  'Associação administrativa pessoa↔unidade, append-only. Não representa contrato, vínculo funcional, lotação oficial nem regência. CPF nunca é armazenado nesta tabela.';
ALTER TABLE public.school_staff_person_link_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.school_staff_person_link_events FROM PUBLIC, anon, authenticated, service_role;
CREATE TRIGGER school_staff_person_link_events_immutable
  BEFORE UPDATE OR DELETE ON public.school_staff_person_link_events
  FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

CREATE INDEX school_staff_person_link_events_current_idx
  ON public.school_staff_person_link_events(school_id, person_id, sequence DESC);

-- Busca por CPF/matrícula/QP-MEC; o CPF só atravessa a fronteira em memória e é comparado por HMAC.
CREATE OR REPLACE FUNCTION public.locate_professional_exact(_school text,_kind text,_value text)
RETURNS TABLE(outcome text,person_id uuid,display_name text,functional_link_logical_ids uuid[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  v text := pg_catalog.regexp_replace(coalesce(_value,''),'[^0-9]','','g');
  pids uuid[];
  o text;
  links uuid[];
BEGIN
  IF auth.uid() IS NULL OR public.s_current_person() IS NULL THEN
    RAISE EXCEPTION 'session:person-required';
  END IF;
  IF NOT (
    public.has_network_capability('localizar-servidor-por-identificador')
    OR public.has_school_capability('localizar-servidor-por-identificador',_school)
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

-- Associação direta e idempotente. Se a identidade ainda não existir, cria apenas a pessoa
-- e o identificador HMAC; jamais cria matrícula, cargo, contrato, lotação ou permissão.
CREATE OR REPLACE FUNCTION public.record_school_staff_person_link(
  _school text, _cpf text, _display_name text, _active boolean
)
RETURNS TABLE(event_id uuid,person_id uuid,display_name text,person_reused boolean,link_version integer,active boolean)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  c text := pg_catalog.regexp_replace(coalesce(_cpf,''),'[^0-9]','','g');
  h text;
  pid uuid;
  pname text;
  reused boolean := false;
  cur record;
  eid uuid;
  seq integer;
  event_kind text;
BEGIN
  IF auth.uid() IS NULL OR public.s_current_person() IS NULL THEN
    RAISE EXCEPTION 'session:person-required';
  END IF;
  IF NOT (
    public.has_network_capability('vincular-servidor-a-unidade')
    OR public.has_school_capability('vincular-servidor-a-unidade',_school)
  ) THEN RAISE EXCEPTION 'staff-link:capability-missing'; END IF;
  IF _active IS NULL THEN RAISE EXCEPTION 'staff-link:active-required'; END IF;
  IF NOT public.technical_cpf_valid(c) THEN RAISE EXCEPTION 'staff-link:cpf-invalid'; END IF;
  h := public.technical_cpf_hmac(c);
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('person-id:'||h));
  SELECT i.person_id INTO pid
  FROM public.institutional_person_identifiers i
  WHERE i.identifier_kind='cpf-hmac' AND i.value=h;
  IF pid IS NULL THEN
    IF NOT coalesce(_active,false) THEN RAISE EXCEPTION 'staff-link:person-not-found'; END IF;
    IF coalesce(pg_catalog.btrim(_display_name),'')='' THEN RAISE EXCEPTION 'staff-link:name-required'; END IF;
    INSERT INTO public.institutional_persons(display_name,actor_nature)
    VALUES(pg_catalog.btrim(_display_name),'pessoa-natural') RETURNING id INTO pid;
    INSERT INTO public.institutional_person_identifiers(person_id,identifier_kind,value)
    VALUES(pid,'cpf-hmac',h);
  ELSE
    reused := true;
  END IF;
  SELECT p.display_name INTO pname FROM public.institutional_persons p WHERE p.id=pid;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('school-staff-link:'||_school||':'||pid));
  SELECT e.* INTO cur FROM public.school_staff_person_link_events e
  WHERE e.school_id=_school AND e.person_id=pid ORDER BY e.sequence DESC LIMIT 1;
  IF cur.id IS NOT NULL AND (cur.event_kind='associado')=_active THEN
    RETURN QUERY SELECT cur.id,pid,pname,reused,cur.sequence,_active;
    RETURN;
  END IF;
  IF NOT coalesce(_active,false) AND (cur.id IS NULL OR cur.event_kind<>'associado') THEN
    RAISE EXCEPTION 'staff-link:not-currently-associated';
  END IF;
  seq := coalesce(cur.sequence,0)+1;
  event_kind := CASE WHEN _active THEN 'associado' ELSE 'desassociado' END;
  INSERT INTO public.school_staff_person_link_events(
    school_id,person_id,sequence,event_kind,author_user_id,author_person_id
  ) VALUES (_school,pid,seq,event_kind,auth.uid(),public.s_current_person())
  RETURNING id INTO eid;
  RETURN QUERY SELECT eid,pid,pname,reused,seq,_active;
END $$;
REVOKE ALL ON FUNCTION public.record_school_staff_person_link(text,text,text,boolean) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.record_school_staff_person_link(text,text,text,boolean) TO authenticated;

-- Capacidade própria para associação pessoa↔unidade. Não concede poderes sobre vínculo funcional.
INSERT INTO public.sigem_capability_catalog(capability_id,origin)
VALUES ('vincular-servidor-a-unidade','decisao-do-proprietario-2026-11-30')
ON CONFLICT (capability_id) DO NOTHING;
INSERT INTO public.sigem_master_reserved_capabilities(capability_id,origin,decided_on)
VALUES ('vincular-servidor-a-unidade','decisao-do-proprietario',DATE '2026-11-30')
ON CONFLICT (capability_id) DO NOTHING;

-- v9 preserva a política homologada v8 e acrescenta só as permissões explícitas:
-- Admin rede; Secretaria na própria escola; CIECE em toda a rede. CIECE também localiza CPF.
DO $do$
DECLARE _v8 uuid; _v9 uuid; _issue text; _delta integer; _base_count integer;
BEGIN
  SELECT id INTO _v8 FROM public.capability_policies
  WHERE logical_policy_id='politica-capacidades-diario' AND version=8 AND status='homologated' FOR UPDATE;
  IF _v8 IS NULL OR EXISTS (
    SELECT 1 FROM public.capability_policies
    WHERE logical_policy_id='politica-capacidades-diario' AND version>8
  ) THEN RAISE EXCEPTION 'staff-link:v8-not-head'; END IF;
  SELECT count(*) INTO _base_count FROM public.capability_policy_rules WHERE policy_id=_v8;
  IF _base_count<>271 THEN RAISE EXCEPTION 'staff-link:v8-shape-divergent'; END IF;
  INSERT INTO public.capability_policies(logical_policy_id,version,supersedes_version_id,status)
  VALUES('politica-capacidades-diario',9,_v8,'draft') RETURNING id INTO _v9;
  INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
  SELECT _v9,engagement_kind_id,capability_id,scope_dimensions
  FROM public.capability_policy_rules WHERE policy_id=_v8;
  WITH additions(kind,cap,scope) AS (VALUES
    ('administrador-geral-do-sigem','vincular-servidor-a-unidade',ARRAY['network']),
    ('secretaria-escolar','vincular-servidor-a-unidade',ARRAY['school']),
    ('ciece-estatistica','vincular-servidor-a-unidade',ARRAY['network']),
    ('ciece-auditoria-coordenacao','vincular-servidor-a-unidade',ARRAY['network']),
    ('ciece-estatistica','localizar-servidor-por-identificador',ARRAY['network']),
    ('ciece-auditoria-coordenacao','localizar-servidor-por-identificador',ARRAY['network'])
  )
  INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
  SELECT _v9,kind,cap,scope FROM additions;
  GET DIAGNOSTICS _delta=ROW_COUNT;
  IF _delta<>6
    OR (SELECT count(*) FROM public.capability_policy_rules WHERE policy_id=_v9)<>_base_count+6
    OR EXISTS (SELECT 1 FROM public.capability_policy_rules WHERE policy_id=_v9 AND (capability_id~'[*%]' OR engagement_kind_id~'[*%]'))
  THEN RAISE EXCEPTION 'staff-link:v9-shape-divergent'; END IF;
  _issue:=public.capability_policy_homologation_issues(_v9,DATE '2026-11-30');
  IF _issue IS NOT NULL THEN RAISE EXCEPTION 'staff-link:v9:%',_issue; END IF;
  UPDATE public.capability_policies
  SET status='homologated',homologated_at=now(),homologation_act_ref=NULL,
      homologation_origin='decisao-do-proprietario',valid_from=DATE '2026-11-30'
  WHERE id=_v9;
END $do$;
