\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('app.expected_person_id',(
  SELECT i.person_id::text FROM public.institutional_person_identifiers i
  WHERE i.identifier_kind='cpf-hmac' AND i.value=public.technical_cpf_hmac('52998224725')
),true);
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
SELECT set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
SELECT set_config('app.person_id','',true);
SELECT set_config('app.network_allowed','false',true);
SELECT set_config('app.school_allowed','false',true);

DO $test$
DECLARE r record; failure text; i integer; expected_person uuid;
BEGIN
  expected_person:=nullif(current_setting('app.expected_person_id',true),'')::uuid;
  IF expected_person IS NULL THEN RAISE EXCEPTION 'dp-lookup-test:fixture-person-missing'; END IF;

  -- CIECE não pode consultar identidade DP, mesmo tendo escopo de rede.
  BEGIN
    PERFORM * FROM public.dp_lookup_person_by_cpf('52998224725');
    RAISE EXCEPTION 'dp-lookup-test:ciece-authorization-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%dp-lookup:capability-required%' THEN RAISE; END IF;
  END;

  -- Conta setorial da Administração Geral pode consultar; o evento identifica o principal.
  PERFORM set_config('request.jwt.claim.sub','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  PERFORM set_config('app.principal_id','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('529.982.247-25');
  IF r.outcome<>'encontrado' OR r.person_id IS DISTINCT FROM expected_person
     OR r.display_name<>'Maria Exemplo' THEN
    RAISE EXCEPTION 'dp-lookup-test:sector-admin-match-failed';
  END IF;
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('111.111.111-11');
  IF r.outcome<>'entrada-invalida' OR r.person_id IS NOT NULL OR r.display_name IS NOT NULL THEN
    RAISE EXCEPTION 'dp-lookup-test:invalid-cpf-not-rejected';
  END IF;
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('16899535009');
  IF r.outcome<>'nao-encontrado' OR r.person_id IS NOT NULL THEN
    RAISE EXCEPTION 'dp-lookup-test:missing-identity-result-invalid';
  END IF;

  -- Human Administrator General acting through a network engagement is also authorized.
  PERFORM set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
  PERFORM set_config('app.principal_id','',true);
  PERFORM set_config('app.person_id','22222222-2222-2222-2222-222222222222',true);
  PERFORM set_config('app.network_allowed','true',true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
  IF r.outcome<>'encontrado' OR r.person_id IS DISTINCT FROM expected_person THEN
    RAISE EXCEPTION 'dp-lookup-test:human-admin-match-failed';
  END IF;
  -- The rolling limit is per authenticated user and includes invalid attempts.
  PERFORM set_config('request.jwt.claim.sub','77777777-7777-7777-7777-777777777777',true);
  FOR i IN 1..20 LOOP
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf('11111111111');
    IF r.outcome<>'entrada-invalida' THEN RAISE EXCEPTION 'dp-lookup-test:invalid-attempt-not-counted'; END IF;
  END LOOP;
  BEGIN
    PERFORM * FROM public.dp_lookup_person_by_cpf('11111111111');
    RAISE EXCEPTION 'dp-lookup-test:rate-limit-not-enforced';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%dp-lookup:rate-limited%' THEN RAISE; END IF;
  END;
END
$test$;

DO $grants$
BEGIN
  IF NOT pg_catalog.has_function_privilege('authenticated','public.dp_lookup_person_by_cpf(text)','EXECUTE')
     OR pg_catalog.has_function_privilege('anon','public.dp_lookup_person_by_cpf(text)','EXECUTE')
     OR pg_catalog.has_function_privilege('service_role','public.dp_lookup_person_by_cpf(text)','EXECUTE') THEN
    RAISE EXCEPTION 'dp-lookup-test:function-grants-not-restricted';
  END IF;
END
$grants$;
RESET ROLE;

DO $audit$
DECLARE failure text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events e
    WHERE e.actor_user_id='dddddddd-dddd-dddd-dddd-dddddddddddd'::uuid
      AND e.actor_principal_id='dddddddd-dddd-dddd-dddd-dddddddddddd'::uuid
      AND e.actor_engagement_id IS NULL AND e.outcome='encontrado'
  ) THEN RAISE EXCEPTION 'dp-lookup-test:sector-principal-audit-missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events e
    WHERE e.actor_user_id='11111111-1111-1111-1111-111111111111'::uuid
      AND e.actor_engagement_id='bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'::uuid
      AND e.actor_principal_id IS NULL AND e.outcome='encontrado'
  ) THEN RAISE EXCEPTION 'dp-lookup-test:human-engagement-audit-missing'; END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='dp_identity_lookup_events'
      AND column_name ~* '(cpf|hmac|name|nome|value|valor|search|pesquis)'
  ) THEN RAISE EXCEPTION 'dp-lookup-test:sensitive-audit-column'; END IF;
  IF (SELECT count(*) FROM public.dp_identity_lookup_events WHERE outcome='encontrado')<2
     OR NOT EXISTS (SELECT 1 FROM public.dp_identity_lookup_events WHERE outcome='entrada-invalida')
     OR NOT EXISTS (SELECT 1 FROM public.dp_identity_lookup_events WHERE outcome='nao-encontrado') THEN
    RAISE EXCEPTION 'dp-lookup-test:audit-outcomes-incomplete';
  END IF;
  BEGIN
    UPDATE public.dp_identity_lookup_events SET outcome='conflito';
    RAISE EXCEPTION 'dp-lookup-test:audit-update-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM public.dp_identity_lookup_events;
    RAISE EXCEPTION 'dp-lookup-test:audit-delete-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
  IF pg_catalog.has_table_privilege('authenticated','public.dp_identity_lookup_events','SELECT')
     OR pg_catalog.has_table_privilege('authenticated','public.dp_identity_lookup_events','INSERT')
     OR pg_catalog.has_table_privilege('authenticated','public.dp_identity_lookup_events','UPDATE')
     OR pg_catalog.has_table_privilege('authenticated','public.dp_identity_lookup_events','DELETE') THEN
    RAISE EXCEPTION 'dp-lookup-test:audit-direct-access-granted';
  END IF;
  IF EXISTS (SELECT 1 FROM public.institutional_person_identifiers WHERE value='52998224725') THEN
    RAISE EXCEPTION 'dp-lookup-test:cpf-plaintext-persisted';
  END IF;
END
$audit$;
ROLLBACK;
