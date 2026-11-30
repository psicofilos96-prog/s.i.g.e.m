\set ON_ERROR_STOP on
BEGIN;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
SELECT set_config('app.person_id','22222222-2222-2222-2222-222222222222',true);
SELECT set_config('app.school_allowed','true',true);
SELECT set_config('app.network_allowed','false',true);

DO $test$
DECLARE first_event record; repeated_event record; removed_event record; network_event record; failure text;
BEGIN
  IF to_regclass('public.school_staff_registration_requests') IS NOT NULL
     OR to_regprocedure('public.request_school_staff_registration(text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'staff-link:legacy-dp-approval-flow-still-exists';
  END IF;

  SELECT * INTO first_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','Maria Exemplo',true,current_date,NULL
  );
  IF first_event.person_reused OR NOT first_event.link_active OR first_event.link_version <> 1 THEN
    RAISE EXCEPTION 'staff-link:first-association-invalid';
  END IF;

  SELECT * INTO repeated_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','Nome alternativo ignorado',true,current_date,NULL
  );
  IF repeated_event.event_id IS DISTINCT FROM first_event.event_id OR repeated_event.link_version <> 1
     OR NOT repeated_event.person_reused THEN
    RAISE EXCEPTION 'staff-link:association-not-idempotent';
  END IF;

  SELECT * INTO removed_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','',false,current_date,'Encerramento do vínculo administrativo com a unidade'
  );
  IF removed_event.link_active OR removed_event.link_version <> 2 THEN
    RAISE EXCEPTION 'staff-link:append-only-ending-invalid';
  END IF;

  PERFORM set_config('app.school_allowed','false',true);
  PERFORM set_config('app.network_allowed','true',true);
  SELECT * INTO network_event FROM public.record_school_staff_person_link(
    'school-2','529.982.247-25','',true,current_date,NULL
  );
  IF NOT network_event.link_active OR network_event.person_id IS DISTINCT FROM first_event.person_id THEN
    RAISE EXCEPTION 'staff-link:network-ciece-scope-failed';
  END IF;

  PERFORM set_config('app.network_allowed','false',true);
  BEGIN
    PERFORM * FROM public.record_school_staff_person_link(
      'school-2','529.982.247-25','',true,current_date,NULL
    );
    RAISE EXCEPTION 'staff-link:unauthorized-write-was-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure = MESSAGE_TEXT;
    IF failure NOT LIKE '%staff:capability-missing%' THEN RAISE; END IF;
  END;

  IF (SELECT count(*) FROM public.school_staff_person_link_events) <> 3 THEN
    RAISE EXCEPTION 'staff-link:unexpected-event-count';
  END IF;
  IF EXISTS (SELECT 1 FROM public.institutional_person_identifiers WHERE value='52998224725') THEN
    RAISE EXCEPTION 'staff-link:cpf-stored-in-plaintext';
  END IF;
  IF (SELECT count(*) FROM public.institutional_person_identifiers WHERE identifier_kind='cpf-hmac') <> 1 THEN
    RAISE EXCEPTION 'staff-link:hmac-identity-not-reused';
  END IF;
  IF (SELECT count(*) FROM public.professional_functional_links) <> 0 THEN
    RAISE EXCEPTION 'staff-link:school-association-mutated-functional-links';
  END IF;
END
$test$;

RESET ROLE;
DO $dp$
DECLARE failure text;
BEGIN
  BEGIN
    INSERT INTO public.institutional_engagements(id,engagement_kind_id)
    VALUES ('cccccccc-cccc-cccc-cccc-cccccccccccc','rh-profissionais-da-rede');
    RAISE EXCEPTION 'staff-link:legacy-dp-role-was-created';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure = MESSAGE_TEXT;
    IF failure NOT LIKE '%engagement:legacy-dp-role-disabled%' THEN RAISE; END IF;
  END;
END
$dp$;

COMMIT;
