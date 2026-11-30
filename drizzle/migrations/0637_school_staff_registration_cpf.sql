-- 0637 — CPF na busca de servidores e solicitação de vinculação pela Secretaria Escolar.
-- A identidade é global; a escola registra solicitação. Vínculo funcional permanece sob competência do RH.
CREATE TABLE public.school_staff_registration_requests (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 school_id text NOT NULL REFERENCES public.institutional_schools(id),
 person_id uuid NOT NULL REFERENCES public.institutional_persons(id),
 person_reused boolean NOT NULL,
 status text NOT NULL DEFAULT 'aguardando-rh' CHECK (status IN ('aguardando-rh','atendida','recusada')),
 author_user_id uuid NOT NULL, author_person_id uuid NOT NULL, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX school_staff_registration_requests_school_created_idx ON public.school_staff_registration_requests(school_id, created_at DESC);
CREATE UNIQUE INDEX school_staff_registration_requests_pending_unique ON public.school_staff_registration_requests(school_id, person_id) WHERE status='aguardando-rh';
COMMENT ON TABLE public.school_staff_registration_requests IS 'Solicitações escolares para inclusão/vinculação. Não cria vínculo funcional, lotação efetiva ou regência.';
ALTER TABLE public.school_staff_registration_requests ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.school_staff_registration_requests TO authenticated;
REVOKE INSERT,UPDATE,DELETE ON public.school_staff_registration_requests FROM anon,authenticated,service_role;
CREATE POLICY school_staff_registration_requests_school_read ON public.school_staff_registration_requests FOR SELECT TO authenticated
 USING (public.has_school_capability('manter-lotacao-da-escola',school_id) OR public.has_school_capability('consultar-quadro-profissional-da-escola',school_id));
CREATE TRIGGER school_staff_registration_requests_immutable BEFORE UPDATE OR DELETE ON public.school_staff_registration_requests FOR EACH ROW EXECUTE FUNCTION public.forbid_mutation();

CREATE OR REPLACE FUNCTION public.locate_professional_exact(_school text,_kind text,_value text)
RETURNS TABLE(outcome text,person_id uuid,display_name text,functional_link_logical_ids uuid[])
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v text:=pg_catalog.regexp_replace(coalesce(_value,''),'[^0-9]','','g'); pids uuid[]; o text; links uuid[];
BEGIN
 IF auth.uid() IS NULL OR public.s_current_person() IS NULL THEN RAISE EXCEPTION 'session:person-required'; END IF;
 IF NOT public.has_school_capability('localizar-servidor-por-identificador',_school) THEN RAISE EXCEPTION 'lookup:capability-missing'; END IF;
 PERFORM public.s_lookup_guard('localizar-servidor',_school,_kind);
 IF _kind='cpf' THEN
  IF NOT public.technical_cpf_valid(v) THEN o:='entrada-invalida';
  ELSE SELECT pg_catalog.array_agg(DISTINCT i.person_id) INTO pids FROM public.institutional_person_identifiers i
    WHERE i.identifier_kind='cpf-hmac' AND i.value=public.technical_cpf_hmac(v); END IF;
 ELSIF _kind='matricula' THEN
  IF pg_catalog.btrim(_value)='' OR pg_catalog.length(_value)>40 THEN o:='entrada-invalida';
  ELSE SELECT pg_catalog.array_agg(DISTINCT l.person_id) INTO pids FROM public.professional_functional_links l WHERE l.functional_registration=pg_catalog.btrim(_value); END IF;
 ELSIF _kind='qp-mec' THEN
  IF pg_catalog.btrim(_value)='' OR pg_catalog.length(_value)>40 THEN o:='entrada-invalida';
  ELSE SELECT pg_catalog.array_agg(DISTINCT i.person_id) INTO pids FROM public.institutional_person_identifiers i WHERE i.identifier_kind='qp-mec' AND i.value=pg_catalog.btrim(_value); END IF;
 ELSE o:='entrada-invalida'; END IF;
 IF o IS NULL THEN o:=CASE WHEN pids IS NULL THEN 'nao-encontrado' WHEN pg_catalog.cardinality(pids)>1 THEN 'conflito' ELSE 'encontrado' END; END IF;
 INSERT INTO public.exact_lookup_events(user_id,purpose,school_id,identifier_kind,outcome) VALUES(auth.uid(),'localizar-servidor',_school,coalesce(_kind,'?'),o);
 IF o<>'encontrado' THEN RETURN QUERY SELECT o,NULL::uuid,NULL::text,NULL::uuid[]; RETURN; END IF;
 SELECT pg_catalog.array_agg(DISTINCT l.logical_id) INTO links FROM public.professional_functional_links l WHERE l.person_id=pids[1];
 RETURN QUERY SELECT 'encontrado'::text,p.id,p.display_name,links FROM public.institutional_persons p WHERE p.id=pids[1];
END $$;
REVOKE ALL ON FUNCTION public.locate_professional_exact(text,text,text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.locate_professional_exact(text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.request_school_staff_registration(_school text,_cpf text,_display_name text)
RETURNS TABLE(request_id uuid,person_id uuid,display_name text,person_reused boolean,request_status text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE c text:=pg_catalog.regexp_replace(coalesce(_cpf,''),'[^0-9]','','g'); h text; pid uuid; reused boolean:=false; rid uuid; pname text;
BEGIN
 IF auth.uid() IS NULL OR public.s_current_person() IS NULL THEN RAISE EXCEPTION 'session:person-required'; END IF;
 IF NOT public.has_school_capability('manter-lotacao-da-escola',_school) OR NOT public.has_school_capability('localizar-servidor-por-identificador',_school) THEN RAISE EXCEPTION 'staff:capability-missing'; END IF;
 IF NOT public.technical_cpf_valid(c) THEN RAISE EXCEPTION 'staff:cpf-invalid'; END IF;
 h:=public.technical_cpf_hmac(c); PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('person-id:'||h));
 SELECT i.person_id INTO pid FROM public.institutional_person_identifiers i WHERE i.identifier_kind='cpf-hmac' AND i.value=h;
 IF pid IS NULL THEN
  IF coalesce(pg_catalog.btrim(_display_name),'')='' THEN RAISE EXCEPTION 'staff:name-required'; END IF;
  INSERT INTO public.institutional_persons(display_name,actor_nature) VALUES(pg_catalog.btrim(_display_name),'pessoa-natural') RETURNING id INTO pid;
  INSERT INTO public.institutional_person_identifiers(person_id,identifier_kind,value) VALUES(pid,'cpf-hmac',h);
 ELSE reused:=true; END IF;
 SELECT p.display_name INTO pname FROM public.institutional_persons p WHERE p.id=pid;
 IF EXISTS(SELECT 1 FROM public.school_staff_registration_requests q WHERE q.school_id=_school AND q.person_id=pid AND q.status='aguardando-rh') THEN RAISE EXCEPTION 'staff:request-already-pending'; END IF;
 INSERT INTO public.school_staff_registration_requests(school_id,person_id,person_reused,author_user_id,author_person_id)
 VALUES(_school,pid,reused,auth.uid(),public.s_current_person()) RETURNING id INTO rid;
 RETURN QUERY SELECT rid,pid,pname,reused,'aguardando-rh'::text;
END $$;
REVOKE ALL ON FUNCTION public.request_school_staff_registration(text,text,text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.request_school_staff_registration(text,text,text) TO authenticated;
