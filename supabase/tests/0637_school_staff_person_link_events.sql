\set ON_ERROR_STOP on
BEGIN;
INSERT INTO public.institutional_persons(id,display_name,actor_nature)
VALUES ('99999999-9999-9999-9999-999999999999','Operador de teste','pessoa-natural');
INSERT INTO public.payroll_functional_registrations(
  source_file,source_sha256,sheet,row_no,reference_period,registration_raw,registration_norm,full_name
) VALUES (
  'fixture.xlsx',repeat('c',64),'Servidores',2,'2026-08','12345-6','123456','Servidor de teste'
);
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
SELECT set_config('app.person_id','22222222-2222-2222-2222-222222222222',true);
SELECT set_config('app.school_allowed','true',true);
SELECT set_config('app.network_allowed','false',true);

DO $test$
DECLARE
  first_event record; repeated_event record; removed_event record;
  school_principal_event record; network_event record; lookup_result record; failure text;
  dp_batch uuid; stage_result jsonb; detail_result jsonb; functional_write jsonb;
BEGIN
  IF to_regclass('public.school_staff_registration_requests') IS NOT NULL
     OR to_regprocedure('public.request_school_staff_registration(text,text,text)') IS NOT NULL THEN
    RAISE EXCEPTION 'staff-link:legacy-dp-approval-flow-still-exists';
  END IF;

  -- Secretaria com atuação individual associa sua própria unidade.
  SELECT * INTO first_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','Maria Exemplo',true,current_date,NULL
  );
  IF first_event.person_reused OR NOT first_event.link_active OR first_event.link_version<>1
     OR NOT EXISTS (SELECT 1 FROM public.school_staff_person_link_events e
                    WHERE e.id=first_event.event_id
                      AND e.authorizing_engagement_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid
                      AND e.authorizing_principal_id IS NULL AND e.capability_policy_id IS NOT NULL) THEN
    RAISE EXCEPTION 'staff-link:first-association-invalid';
  END IF;
  SELECT * INTO repeated_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','Nome alternativo ignorado',true,current_date,NULL
  );
  IF repeated_event.event_id IS DISTINCT FROM first_event.event_id
     OR repeated_event.link_version<>1 OR NOT repeated_event.person_reused THEN
    RAISE EXCEPTION 'staff-link:association-not-idempotent';
  END IF;
  SELECT * INTO removed_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','',false,current_date,'Encerramento da associação administrativa'
  );
  IF removed_event.link_active OR removed_event.link_version<>2 THEN
    RAISE EXCEPTION 'staff-link:append-only-ending-invalid';
  END IF;

  -- Secretaria também pode operar como principal setorial limitado à própria escola.
  PERFORM set_config('app.person_id','',true);
  PERFORM set_config('app.principal_id','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',true);
  PERFORM set_config('app.school_allowed','false',true);
  PERFORM set_config('app.network_allowed','false',true);
  SELECT * INTO school_principal_event FROM public.record_school_staff_person_link(
    'school-1','529.982.247-25','',true,current_date,NULL
  );
  IF school_principal_event.link_version<>3
     OR NOT EXISTS (SELECT 1 FROM public.school_staff_person_link_events e
                    WHERE e.id=school_principal_event.event_id
                      AND e.authorizing_principal_id='eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'::uuid
                      AND e.authorizing_sector_rules_version=9
                      AND e.authorizing_engagement_id IS NULL) THEN
    RAISE EXCEPTION 'staff-link:school-principal-audit-failed';
  END IF;

  -- CIECE opera como principal de rede, sem pessoa funcional vinculada.
  PERFORM set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
  SELECT * INTO network_event FROM public.record_school_staff_person_link(
    'school-2','529.982.247-25','',true,current_date,NULL
  );
  IF NOT network_event.link_active OR network_event.person_id IS DISTINCT FROM first_event.person_id
     OR NOT EXISTS (SELECT 1 FROM public.school_staff_person_link_events e
                    WHERE e.id=network_event.event_id
                      AND e.authorizing_principal_id='cccccccc-cccc-cccc-cccc-cccccccccccc'::uuid
                      AND e.authorizing_sector_rules_version=9
                      AND e.authorizing_engagement_id IS NULL) THEN
    RAISE EXCEPTION 'staff-link:network-ciece-scope-failed';
  END IF;
  SELECT * INTO lookup_result FROM public.locate_professional_exact(
    'school-2','cpf','529.982.247-25'
  );
  IF lookup_result.outcome<>'encontrado' OR lookup_result.person_id IS DISTINCT FROM first_event.person_id THEN
    RAISE EXCEPTION 'staff-link:ciece-network-lookup-failed';
  END IF;

  -- Secretaria não consegue usar o principal de uma escola para vincular outra.
  PERFORM set_config('app.principal_id','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',true);
  BEGIN
    PERFORM * FROM public.record_school_staff_person_link(
      'school-2','529.982.247-25','',true,current_date,NULL
    );
    RAISE EXCEPTION 'staff-link:school-principal-cross-school-write-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%staff:capability-missing%' THEN RAISE; END IF;
  END;

  -- CIECE tem leitura de rede; usa esse escopo para conferir o ledger completo sob RLS.
  PERFORM set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
  IF (SELECT count(*) FROM public.school_staff_person_link_events)<>4 THEN
    RAISE EXCEPTION 'staff-link:unexpected-event-count';
  END IF;

  -- CIECE mantém associação de rede, mas não recebe acesso à Central de Importações.
  PERFORM set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
  BEGIN
    PERFORM public.stage_import_batch(
      'resultado-avaliacao-institucional',1,'avaliacao.csv',repeat('a',64),
      '[{"line_ref":"1","raw":{},"normalized":{},"identity_key":"estudante:1","outcome":"valida","reasons":[]}]'::jsonb,
      NULL,NULL
    );
    RAISE EXCEPTION 'staff-link:ciece-staged-generic-import';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:gerir-importacao-de-dados%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.stage_import_batch(
      'dp-quadro-funcional',2,'servidores.xlsx',repeat('b',64),
      '[{"line_ref":"1","raw":{},"normalized":{},"identity_key":"matricula:1","outcome":"valida","reasons":[]}]'::jsonb,
      NULL,NULL
    );
    RAISE EXCEPTION 'staff-link:non-admin-staged-dp-file';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:gerir-importacao-de-dados%' THEN RAISE; END IF;
  END;

  -- A Administração Geral, inclusive principal setorial, registra autoria sem pessoa/engagement fictícios.
  PERFORM set_config('app.principal_id','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  stage_result := public.stage_import_batch(
    'dp-quadro-funcional',2,'servidores.xlsx',repeat('b',64),
    '[{"line_ref":"1","raw":{},"normalized":{},"identity_key":"matricula:1","outcome":"valida","reasons":[]}]'::jsonb,
    NULL,NULL
  );
  dp_batch := (stage_result->>'id')::uuid;

  -- CIECE não consegue listar, abrir ou registrar eventos na Central de Importações.
  PERFORM set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
  BEGIN
    PERFORM public.import_batches_list();
    RAISE EXCEPTION 'staff-link:ciece-listed-import-batches';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:gerir-importacao-de-dados%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.import_batch_detail(dp_batch);
    RAISE EXCEPTION 'staff-link:non-admin-read-dp-batch';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:gerir-importacao-de-dados%' THEN RAISE; END IF;
  END;
  BEGIN
    PERFORM public.record_import_event(dp_batch,NULL,'confirmacao',NULL,'');
    RAISE EXCEPTION 'staff-link:non-admin-recorded-dp-event';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:gerir-importacao-de-dados%' THEN RAISE; END IF;
  END;

  PERFORM set_config('app.principal_id','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  IF (SELECT count(*) FROM public.import_batches_list())<>1 THEN
    RAISE EXCEPTION 'staff-link:admin-cannot-see-dp-batch';
  END IF;
  detail_result := public.import_batch_detail(dp_batch);
  IF jsonb_array_length(detail_result->'rows')<>1 THEN
    RAISE EXCEPTION 'staff-link:admin-dp-detail-failed';
  END IF;
  PERFORM public.record_import_event(dp_batch,NULL,'confirmacao',NULL,'Conferência administrativa');

  -- Registro funcional: somente a conta principal da Administração Geral pode gravar.
  PERFORM set_config('app.person_id','99999999-9999-9999-9999-999999999999',true);
  PERFORM set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
  BEGIN
    PERFORM public.record_payroll_person_link(
      '123456',0,'vincular',first_event.person_id,
      'Evidência documental conferida','functional-link-ciece-denied'
    );
    RAISE EXCEPTION 'staff-link:ciece-wrote-functional-registration';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:manter-registro-funcional%' THEN RAISE; END IF;
  END;

  PERFORM set_config('app.principal_id','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',true);
  BEGIN
    PERFORM public.record_payroll_person_link(
      '123456',0,'vincular',first_event.person_id,
      'Evidência documental conferida','functional-link-secretariat-denied'
    );
    RAISE EXCEPTION 'staff-link:secretariat-wrote-functional-registration';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%capability:manter-registro-funcional%' THEN RAISE; END IF;
  END;

  PERFORM set_config('app.principal_id','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  functional_write := public.record_payroll_person_link(
    '123456',0,'vincular',first_event.person_id,
    'Evidência documental conferida','functional-link-admin-accepted'
  );
  IF functional_write->>'status'<>'registrado'
     OR functional_write->>'seq'<>'1' THEN
    RAISE EXCEPTION 'staff-link:admin-functional-registration-write-failed';
  END IF;

  IF NOT pg_catalog.has_function_privilege('authenticated',
       'public.record_school_staff_person_link(text,text,text,boolean,date,text)','EXECUTE')
     OR pg_catalog.has_function_privilege('anon',
       'public.record_school_staff_person_link(text,text,text,boolean,date,text)','EXECUTE')
     OR pg_catalog.has_function_privilege('service_role',
       'public.record_school_staff_person_link(text,text,text,boolean,date,text)','EXECUTE') THEN
    RAISE EXCEPTION 'staff-link:rpc-grants-not-restricted';
  END IF;
  IF pg_catalog.has_table_privilege('authenticated','public.school_staff_person_link_events','INSERT')
     OR pg_catalog.has_table_privilege('authenticated','public.school_staff_person_link_events','UPDATE')
     OR pg_catalog.has_table_privilege('authenticated','public.school_staff_person_link_events','DELETE') THEN
    RAISE EXCEPTION 'staff-link:direct-ledger-write-granted';
  END IF;
  IF NOT (SELECT c.relrowsecurity FROM pg_catalog.pg_class c
          WHERE c.oid='public.school_staff_person_link_events'::regclass) THEN
    RAISE EXCEPTION 'staff-link:rls-disabled';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema='public' AND table_name='school_staff_person_link_events'
               AND column_name ILIKE '%cpf%') THEN
    RAISE EXCEPTION 'staff-link:cpf-column-in-event-ledger';
  END IF;
END
$test$;
RESET ROLE;

DO $functional_audit$
BEGIN
  IF (SELECT count(*) FROM public.payroll_registration_person_links WHERE registration_norm='123456')<>1
     OR NOT EXISTS (
       SELECT 1 FROM public.payroll_registration_person_links
       WHERE registration_norm='123456'
         AND decided_by_person_id='99999999-9999-9999-9999-999999999999'
         AND decided_by_user_id='11111111-1111-1111-1111-111111111111'
         AND action='vincular'
     ) THEN
    RAISE EXCEPTION 'staff-link:admin-functional-registration-audit-failed';
  END IF;
END
$functional_audit$;

DO $append_only$
DECLARE failure text;
BEGIN
  BEGIN
    UPDATE public.school_staff_person_link_events SET reason='mutação indevida' WHERE version=1;
    RAISE EXCEPTION 'staff-link:ledger-update-was-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
  BEGIN
    DELETE FROM public.school_staff_person_link_events WHERE version=1;
    RAISE EXCEPTION 'staff-link:ledger-delete-was-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%append-only%' THEN RAISE; END IF;
  END;
END
$append_only$;

DO $dp$
DECLARE failure text;
BEGIN
  BEGIN
    INSERT INTO public.institutional_engagements(id,engagement_kind_id)
    VALUES ('cccccccc-cccc-cccc-cccc-cccccccccccc','rh-profissionais-da-rede');
    RAISE EXCEPTION 'staff-link:legacy-dp-role-was-created';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%engagement:legacy-dp-role-disabled%' THEN RAISE; END IF;
  END;
END
$dp$;

DO $audit$
BEGIN
  -- Consultas de auditoria feitas como owner do teste; authenticated não recebe SELECT direto nas tabelas.
  IF NOT EXISTS (SELECT 1 FROM public.import_batches
                 WHERE adapter_id='dp-quadro-funcional' AND source_sha256=repeat('b',64)
                   AND operator_engagement IS NULL
                   AND operator_principal_id='dddddddd-dddd-dddd-dddd-dddddddddddd'
                   AND operator_person IS NULL) THEN
    RAISE EXCEPTION 'staff-link:admin-principal-audit-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.import_batch_events e
                 JOIN public.import_batches b ON b.id=e.batch_id
                 WHERE b.adapter_id='dp-quadro-funcional' AND b.source_sha256=repeat('b',64)
                   AND e.kind='confirmacao' AND e.actor_engagement IS NULL
                   AND e.actor_principal_id='dddddddd-dddd-dddd-dddd-dddddddddddd') THEN
    RAISE EXCEPTION 'staff-link:admin-principal-event-audit-missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.institutional_person_identifiers WHERE value='52998224725') THEN
    RAISE EXCEPTION 'staff-link:cpf-stored-in-plaintext';
  END IF;
  IF (SELECT count(*) FROM public.institutional_person_identifiers WHERE identifier_kind='cpf-hmac')<>1 THEN
    RAISE EXCEPTION 'staff-link:hmac-identity-not-reused';
  END IF;
  IF (SELECT count(*) FROM public.professional_functional_links)<>0 THEN
    RAISE EXCEPTION 'staff-link:school-association-mutated-functional-links';
  END IF;
END
$audit$;

DO $policy$
DECLARE current_policy uuid; current_version integer; origin text;
BEGIN
  SELECT p.id,p.version,p.homologation_origin
    INTO current_policy,current_version,origin
  FROM public.capability_policies p
  WHERE p.logical_policy_id='politica-capacidades-diario'
    AND p.status='homologated'
    AND NOT EXISTS (
      SELECT 1 FROM public.capability_policies successor
      WHERE successor.supersedes_version_id=p.id AND successor.status='homologated'
    )
  ORDER BY p.version DESC LIMIT 1;
  IF current_version<>10 OR origin<>'decisao-do-proprietario' THEN
    RAISE EXCEPTION 'staff-link:policy-v10-not-active';
  END IF;
  IF EXISTS (SELECT 1 FROM public.capability_policy_rules r
             WHERE r.policy_id=current_policy AND r.engagement_kind_id='rh-profissionais-da-rede') THEN
    RAISE EXCEPTION 'staff-link:legacy-dp-profile-still-in-current-policy';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='ciece-estatistica'
                   AND r.capability_id='localizar-servidor-por-identificador'
                   AND r.scope_dimensions=ARRAY['network']::text[]) THEN
    RAISE EXCEPTION 'staff-link:ciece-network-lookup-capability-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='ciece-estatistica'
                   AND r.capability_id='vincular-servidor-a-unidade'
                   AND r.scope_dimensions=ARRAY['network']::text[]) THEN
    RAISE EXCEPTION 'staff-link:ciece-network-link-capability-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='administrador-geral-do-sigem'
                   AND r.capability_id='gerir-importacao-de-dados'
                   AND r.scope_dimensions=ARRAY['network']::text[]) THEN
    RAISE EXCEPTION 'staff-link:administrator-import-capability-missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.capability_policy_rules r
             WHERE r.policy_id=current_policy
               AND r.engagement_kind_id IN ('ciece-estatistica','ciece-auditoria-coordenacao')
               AND r.capability_id IN ('gerir-importacao-de-dados','gerir-importacao-de-servidores-dp')) THEN
    RAISE EXCEPTION 'staff-link:ciece-import-capability-granted';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='administrador-geral-do-sigem'
                   AND r.capability_id='gerir-importacao-de-servidores-dp'
                   AND r.scope_dimensions=ARRAY['network']::text[]) THEN
    RAISE EXCEPTION 'staff-link:admin-dp-import-capability-missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.capability_policy_rules r
             WHERE r.policy_id=current_policy AND r.engagement_kind_id IN ('ciece-estatistica','ciece-auditoria-coordenacao')
               AND r.capability_id='gerir-importacao-de-servidores-dp') THEN
    RAISE EXCEPTION 'staff-link:ciece-dp-import-capability-granted';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='secretaria-escolar'
                   AND r.capability_id='vincular-servidor-a-unidade'
                   AND r.scope_dimensions=ARRAY['school']::text[]) THEN
    RAISE EXCEPTION 'staff-link:secretariat-school-scope-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='administrador-geral-do-sigem'
                   AND r.capability_id='vincular-servidor-a-unidade'
                   AND r.scope_dimensions=ARRAY['network']::text[]) THEN
    RAISE EXCEPTION 'staff-link:administrator-network-link-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.policy_id=current_policy AND r.engagement_kind_id='administrador-geral-do-sigem'
                   AND r.capability_id='manter-registro-funcional'
                   AND r.scope_dimensions=ARRAY['network']::text[]) THEN
    RAISE EXCEPTION 'staff-link:admin-functional-registration-capability-missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.capability_policy_rules r
             WHERE r.policy_id=current_policy
               AND r.engagement_kind_id<>'administrador-geral-do-sigem'
               AND r.capability_id='manter-registro-funcional') THEN
    RAISE EXCEPTION 'staff-link:functional-registration-capability-leaked';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policy_rules r
                 WHERE r.engagement_kind_id='rh-profissionais-da-rede'
                   AND r.policy_id='8a903ea8-7c37-4dc6-9730-7299dad11fc6') THEN
    RAISE EXCEPTION 'staff-link:historical-dp-policy-was-not-preserved';
  END IF;
  IF public.current_sector_rules_version(current_date)<>10 THEN
    RAISE EXCEPTION 'staff-link:sector-rules-v10-not-active';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sector_station_rules
                 WHERE rules_version=10 AND station_code='administracao_geral'
                   AND capability_id='manter-registro-funcional') THEN
    RAISE EXCEPTION 'staff-link:admin-station-functional-registration-capability-missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sector_station_rules
             WHERE rules_version=10 AND station_code<>'administracao_geral'
               AND capability_id='manter-registro-funcional') THEN
    RAISE EXCEPTION 'staff-link:functional-registration-station-capability-leaked';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sector_station_rules
                 WHERE rules_version=9 AND station_code='ciece'
                   AND capability_id='localizar-servidor-por-identificador') OR
     NOT EXISTS (SELECT 1 FROM public.sector_station_rules
                 WHERE rules_version=9 AND station_code='ciece'
                   AND capability_id='vincular-servidor-a-unidade') THEN
    RAISE EXCEPTION 'staff-link:ciece-sector-network-capabilities-missing';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sector_station_rules
             WHERE rules_version=9 AND station_code='ciece'
               AND capability_id='gerir-importacao-de-servidores-dp') THEN
    RAISE EXCEPTION 'staff-link:ciece-sector-dp-import-capability-granted';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sector_station_rules
             WHERE rules_version=9 AND station_code='ciece'
               AND capability_id='gerir-importacao-de-dados') THEN
    RAISE EXCEPTION 'staff-link:ciece-sector-general-import-capability-granted';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sector_station_rules
                 WHERE rules_version=9 AND station_code='administracao_geral'
                   AND capability_id='gerir-importacao-de-dados') THEN
    RAISE EXCEPTION 'staff-link:admin-sector-general-import-capability-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sector_station_rules
                 WHERE rules_version=9 AND station_code='administracao_geral'
                   AND capability_id='gerir-importacao-de-servidores-dp') THEN
    RAISE EXCEPTION 'staff-link:admin-sector-dp-import-capability-missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sector_station_rules
                 WHERE rules_version=9 AND station_code='secretaria_escolar'
                   AND capability_id='vincular-servidor-a-unidade') THEN
    RAISE EXCEPTION 'staff-link:school-sector-link-capability-missing';
  END IF;
END
$policy$;

DO $dp_import$
DECLARE failure text;
BEGIN
  PERFORM set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
  BEGIN
    PERFORM public.assert_dp_staff_import_authority('dp-quadro-funcional');
    RAISE EXCEPTION 'staff-link:non-admin-dp-import-was-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure=MESSAGE_TEXT;
    IF failure NOT LIKE '%import:dp-staff-capability-required%' THEN RAISE; END IF;
  END;
  PERFORM public.assert_dp_staff_import_authority('resultado-avaliacao-institucional');
  PERFORM set_config('app.principal_id','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  PERFORM public.assert_dp_staff_import_authority('dp-quadro-funcional');
END
$dp_import$;
COMMIT;
