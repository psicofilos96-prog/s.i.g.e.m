DO $roles$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN CREATE ROLE authenticated NOLOGIN; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN CREATE ROLE anon NOLOGIN; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='service_role') THEN CREATE ROLE service_role NOLOGIN; END IF;
END
$roles$;

CREATE SCHEMA auth;
CREATE SCHEMA extensions;
CREATE EXTENSION pgcrypto WITH SCHEMA extensions;

CREATE TABLE public.institutional_schools (id text PRIMARY KEY);
CREATE TABLE public.institutional_persons (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 display_name text NOT NULL,
 actor_nature text NOT NULL
);
CREATE TABLE public.institutional_person_identifiers (
 person_id uuid NOT NULL REFERENCES public.institutional_persons(id),
 identifier_kind text NOT NULL,
 value text NOT NULL,
 UNIQUE(identifier_kind,value)
);
CREATE TABLE public.institutional_engagements (
 id uuid PRIMARY KEY,
 engagement_kind_id text NOT NULL,
 person_id uuid,
 valid_from date DEFAULT current_date,
 valid_until date,
 scope_level text,
 school_id text
);
CREATE TABLE public.institutional_sector_principals (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),auth_user_id uuid NOT NULL,principal_kind text NOT NULL DEFAULT 'sector_account',
 station_code text NOT NULL,scope_kind text NOT NULL,school_id text,valid_from date NOT NULL DEFAULT current_date,
 provenance text NOT NULL,provisioning_operation text NOT NULL,created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.sector_station_rule_versions (
 rules_version integer PRIMARY KEY,status text NOT NULL,valid_from date NOT NULL,decision_ref text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.sector_station_rules (
 rules_version integer NOT NULL REFERENCES public.sector_station_rule_versions(rules_version),
 station_code text NOT NULL,capability_id text NOT NULL,decision_ref text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(rules_version,station_code,capability_id)
);

CREATE TABLE public.capability_policies (
 id uuid PRIMARY KEY,
 logical_policy_id text NOT NULL,
 version integer NOT NULL,
 supersedes_version_id uuid REFERENCES public.capability_policies(id),
 status text NOT NULL,
 valid_from date,
 valid_until date,
 homologated_at timestamptz,
 homologation_act_ref text,
 homologated_by uuid,
 homologation_origin text,
 created_at timestamptz DEFAULT now(),
 created_by uuid,
 UNIQUE(logical_policy_id,version)
);
CREATE TABLE public.capability_policy_rules (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 policy_id uuid NOT NULL REFERENCES public.capability_policies(id),
 engagement_kind_id text NOT NULL,
 capability_id text NOT NULL,
 scope_dimensions text[] NOT NULL,
 UNIQUE(policy_id,engagement_kind_id,capability_id)
);
CREATE TABLE public.sigem_capability_catalog (
 capability_id text PRIMARY KEY,
 origin text NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.sigem_master_reserved_capabilities (
 capability_id text PRIMARY KEY,
 origin text NOT NULL,
 decided_on date NOT NULL,
 recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.exact_lookup_events (
 user_id uuid NOT NULL,purpose text NOT NULL,school_id text,identifier_kind text NOT NULL,outcome text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.professional_functional_links (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), logical_id uuid NOT NULL, person_id uuid NOT NULL,
 functional_registration text
);

INSERT INTO public.institutional_schools(id) VALUES ('school-1'),('school-2');
INSERT INTO public.institutional_sector_principals(id,auth_user_id,station_code,scope_kind,school_id,provenance,provisioning_operation)
VALUES
 ('cccccccc-cccc-cccc-cccc-cccccccccccc','cccccccc-cccc-cccc-cccc-cccccccccccc','ciece','network',NULL,'fixture','ciece-fixture'),
 ('dddddddd-dddd-dddd-dddd-dddddddddddd','dddddddd-dddd-dddd-dddd-dddddddddddd','administracao_geral','network',NULL,'fixture','admin-fixture'),
 ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','secretaria_escolar','school','school-1','fixture','school-fixture');
INSERT INTO public.sector_station_rule_versions(rules_version,status,valid_from,decision_ref)
VALUES (7,'homologated','2026-10-01','fixture-v7');
INSERT INTO public.sector_station_rules(rules_version,station_code,capability_id,decision_ref)
VALUES
 (7,'ciece','gerir-importacao-de-dados','fixture-v7'),
 (7,'administracao_geral','gerir-importacao-de-dados','fixture-v7'),
 (7,'administracao_geral','localizar-servidor-por-identificador','fixture-v7'),
 (7,'secretaria_escolar','localizar-servidor-por-identificador','fixture-v7'),
 (7,'secretaria_escolar','consultar-quadro-profissional-da-escola','fixture-v7');

INSERT INTO public.institutional_engagements(id,engagement_kind_id)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','secretaria-escolar');
INSERT INTO public.institutional_engagements(id,engagement_kind_id,person_id,scope_level)
VALUES ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','administrador-geral-do-sigem','22222222-2222-2222-2222-222222222222','rede');
INSERT INTO public.capability_policies(id,logical_policy_id,version,status,valid_from,homologation_origin)
VALUES ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','politica-capacidades-diario',8,'homologated','2026-10-05','decisao-do-proprietario');
INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
VALUES
 ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','administrador-geral-do-sigem','localizar-servidor-por-identificador',ARRAY['network']::text[]),
 ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','administrador-geral-do-sigem','manter-lotacao-da-escola',ARRAY['network']::text[]),
 ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','secretaria-escolar','localizar-servidor-por-identificador',ARRAY['school']::text[]),
 ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','secretaria-escolar','manter-lotacao-da-escola',ARRAY['school']::text[]),
 ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','rh-profissionais-da-rede','consultar-registro-funcional',ARRAY['network']::text[]),
 ('8a903ea8-7c37-4dc6-9730-7299dad11fc6','rh-profissionais-da-rede','manter-registro-funcional',ARRAY['network']::text[]);

CREATE TABLE public.import_technical_adoptions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),source_sha256 text NOT NULL,executed_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.import_batches (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),adapter_id text NOT NULL,adapter_version integer NOT NULL,
 source_name text NOT NULL,source_sha256 text NOT NULL,staged_sha256 text NOT NULL,row_count integer NOT NULL,
 reprocesses_id uuid,source_ref text,operator uuid NOT NULL,operator_person text,operator_engagement uuid,
 received_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.import_batch_rows (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),batch_id uuid NOT NULL REFERENCES public.import_batches(id),
 line_ref text NOT NULL,raw jsonb NOT NULL,normalized jsonb,identity_key text,outcome text,reasons text[] NOT NULL DEFAULT '{}'
);
CREATE TABLE public.import_batch_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),batch_id uuid NOT NULL REFERENCES public.import_batches(id),
 row_id uuid,kind text NOT NULL,canonical_ref text,detail text,actor uuid NOT NULL,actor_engagement uuid,
 recorded_at timestamptz NOT NULL DEFAULT now()
);

CREATE FUNCTION public.current_person_id() RETURNS text LANGUAGE sql STABLE AS $fn$
 SELECT current_setting('app.person_id',true)
$fn$;
CREATE FUNCTION public.import_grant() RETURNS uuid LANGUAGE sql STABLE AS $fn$
 SELECT CASE WHEN nullif(current_setting('app.principal_id',true),'') IS NOT NULL
   THEN NULL::uuid ELSE 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid END
$fn$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
CREATE FUNCTION public.s_current_person() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT nullif(current_setting('app.person_id',true),'')::uuid
$$;
CREATE FUNCTION public.current_sector_rules_version(_on date DEFAULT current_date) RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $fn$
 SELECT max(rules_version) FROM public.sector_station_rule_versions
 WHERE status='homologated' AND valid_from<=_on
$fn$;
CREATE FUNCTION public.current_principal_id(_on date DEFAULT current_date) RETURNS uuid
LANGUAGE sql STABLE AS $fn$
 SELECT nullif(current_setting('app.principal_id',true),'')::uuid
$fn$;
CREATE FUNCTION public.sector_station_grants(_on date DEFAULT current_date)
RETURNS TABLE(principal_id uuid,station_code text,capability_id text,rules_version integer,scope_level text,school_id text)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $fn$
 SELECT p.id,p.station_code,r.capability_id,r.rules_version,
   CASE WHEN p.scope_kind='network' THEN 'rede' ELSE 'escola' END,p.school_id
 FROM public.institutional_sector_principals p
 JOIN public.sector_station_rules r ON r.station_code=p.station_code
 WHERE p.id=public.current_principal_id(_on)
   AND r.rules_version=public.current_sector_rules_version(_on)
   AND p.valid_from<=_on
$fn$;

CREATE FUNCTION public.forbid_mutation() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'append-only'; END
$$;
CREATE FUNCTION public.has_school_capability(_capability text,_school text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $fn$
 SELECT EXISTS (
   SELECT 1 FROM public.sector_station_grants(current_date) g
   WHERE g.capability_id=_capability AND g.scope_level='escola' AND g.school_id=_school
 ) OR (
   current_setting('app.school_allowed',true)='true'
   AND _school='school-1'
   AND _capability IN ('manter-lotacao-da-escola','localizar-servidor-por-identificador','consultar-quadro-profissional-da-escola','vincular-servidor-a-unidade')
 )
$fn$;
CREATE FUNCTION public.has_network_capability(_capability text) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $fn$
 SELECT EXISTS (
   SELECT 1 FROM public.sector_station_grants(current_date) g
   WHERE g.capability_id=_capability AND g.scope_level='rede'
 ) OR (
   current_setting('app.network_allowed',true)='true'
   AND _capability IN ('manter-lotacao-da-escola','localizar-servidor-por-identificador','vincular-servidor-a-unidade','manter-registro-funcional')
 )
$fn$;
CREATE FUNCTION public.effective_scope_capabilities(_on date DEFAULT current_date)
RETURNS TABLE(
 capability_id text,engagement_id uuid,policy_id uuid,policy_version integer,scope_level text,school_id text
)
LANGUAGE sql STABLE AS $fn$
 SELECT x.capability_id,CASE WHEN x.capability_id='gerir-importacao-de-servidores-dp' THEN 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'::uuid ELSE 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid END,p.id,p.version,x.scope_level,x.school_id
 FROM (VALUES
   ('vincular-servidor-a-unidade','escola','school-1'),
   ('vincular-servidor-a-unidade','rede',NULL::text),
  ('gerir-importacao-de-servidores-dp','rede',NULL::text)
 ) x(capability_id,scope_level,school_id)
 CROSS JOIN LATERAL (
   SELECT cp.id,cp.version FROM public.capability_policies cp
   WHERE cp.logical_policy_id='politica-capacidades-diario' AND cp.status='homologated'
   ORDER BY cp.version DESC LIMIT 1
 ) p
 WHERE (x.scope_level='escola' AND current_setting('app.school_allowed',true)='true')
    OR (x.scope_level='rede' AND current_setting('app.network_allowed',true)='true')
 UNION ALL
 SELECT g.capability_id,NULL::uuid,NULL::uuid,NULL::integer,g.scope_level,g.school_id
 FROM public.sector_station_grants(_on) g
$fn$;
CREATE FUNCTION public.s_lookup_guard(_purpose text,_school text,_kind text) RETURNS void
LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.technical_cpf_valid(_cpf text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $cpf$ SELECT _cpf IN ('52998224725','16899535009') $cpf$;
CREATE FUNCTION public.technical_cpf_hmac(_cpf text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$ SELECT encode(extensions.digest('sigem-test:'||_cpf,'sha256'),'hex') $$;
CREATE FUNCTION public.capability_policy_homologation_issues(_policy uuid,_valid_from date) RETURNS text
LANGUAGE sql STABLE AS $$ SELECT NULL::text $$;

GRANT USAGE ON SCHEMA auth TO authenticated;
GRANT EXECUTE ON FUNCTION auth.uid() TO authenticated;
GRANT EXECUTE ON FUNCTION public.s_current_person() TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_school_capability(text,text),public.has_network_capability(text) TO authenticated;
