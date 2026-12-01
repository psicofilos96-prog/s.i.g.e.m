DO $verify$
BEGIN
  IF to_regclass('public.school_staff_person_link_events') IS NULL THEN RAISE EXCEPTION 'verify:0637-table'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.capability_policies WHERE logical_policy_id='politica-capacidades-diario' AND version=9 AND status='homologated') THEN RAISE EXCEPTION 'verify:0638-policy-v9'; END IF;
  IF (SELECT count(*) FROM public.sigem_master_reserved_capabilities WHERE capability_id IN ('gerir-importacao-de-dados','manter-registro-funcional','vincular-servidor-a-unidade','gerir-importacao-de-servidores-dp'))<>4 THEN RAISE EXCEPTION 'verify:0638-reservations'; END IF;
  IF to_regprocedure('public.assert_dp_staff_import_authority(text)') IS NULL THEN RAISE EXCEPTION 'verify:0639-dp-guard'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.sector_station_rule_versions WHERE rules_version=9 AND status='homologated') THEN RAISE EXCEPTION 'verify:0640-sector-v9'; END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='import_batches' AND column_name='operator_principal_id') THEN RAISE EXCEPTION 'verify:0640-principal'; END IF;
  IF EXISTS (SELECT 1 FROM public.sector_station_rules WHERE rules_version=9 AND station_code='ciece' AND capability_id IN ('gerir-importacao-de-dados','gerir-importacao-de-servidores-dp')) THEN RAISE EXCEPTION 'verify:0640-ciece-import'; END IF;
END
$verify$;