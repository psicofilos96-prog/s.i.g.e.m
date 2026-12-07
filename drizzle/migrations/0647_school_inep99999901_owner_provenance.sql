-- 0647 — Nova versão cadastral da escola inep-99999901 com proveniência de decisão do proprietário.
-- Decisão do proprietário (2026-12-07): a escola deixa de ser de teste e passa a ser escola real.
-- A linha base de institutional_schools é imutável por trigger e guarda o rótulo original
-- TESTE-FICTICIO-INEP-99999901; esta migration NÃO a altera. A proveniência vigente passa a ser
-- a nova versão do registro cadastral, com o ato "decisao-do-proprietario-2026-12-07".
-- Operação técnica: sem autor humano (NULL), idempotente, não concede capacidade a ninguém.
-- Pré-condição: 0646 aplicada. Se a escola não existir no banco (ex.: CI descartável), a migration não faz nada.

DO $label$
DECLARE
  cur record;
  already boolean;
  v_inep text;
BEGIN
  IF to_regclass('public.institutional_school_record_versions') IS NULL THEN
    RAISE NOTICE 'school-label-0647:record-table-absent-skipped';
    RETURN;
  END IF;
  SELECT EXISTS (
    SELECT 1 FROM public.institutional_school_record_versions
    WHERE school_id = 'inep-99999901'
      AND originating_act_ref = 'decisao-do-proprietario-2026-12-07'
  ) INTO already;
  IF already THEN
    RETURN;
  END IF;

  IF to_regprocedure('public.school_record_version_core(text,uuid,text,text,text,text,boolean,date,text,text,text,text,text,text,boolean,boolean,integer,text,text,text,text[],uuid,uuid,uuid,uuid,integer)') IS NULL THEN
    RAISE NOTICE 'school-label-0647:core-missing-skipped';
    RETURN;
  END IF;

  SELECT * INTO cur FROM public.institutional_school_record_versions
  WHERE school_id = 'inep-99999901' ORDER BY version_number DESC LIMIT 1;
  IF cur.id IS NULL THEN
    RAISE NOTICE 'school-label-0647:school-record-absent-skipped';
    RETURN;
  END IF;

  SELECT value INTO v_inep FROM public.institutional_school_identifiers
  WHERE school_id = 'inep-99999901' AND identifier_kind = 'inep';

  PERFORM public.school_record_version_core(
    'inep-99999901',               -- _school
    cur.id,                        -- _base_version_id (versão vigente)
    cur.official_name,
    cur.address,
    cur.district,
    cur.location_kind,
    cur.active,
    CURRENT_DATE,                  -- _valid_from
    'Decisão do proprietário, 2026-12-07: escola de teste passa a escola real da rede.',
    'decisao-do-proprietario-2026-12-07',
    v_inep,
    NULL,                          -- _network_code
    cur.phone,
    cur.institutional_email,
    cur.own_building,
    cur.hard_access,
    cur.classroom_count,
    cur.administrative_dependency,
    cur.private_school_category,
    cur.partnership_public_authority,
    ARRAY[]::text[],               -- _clear_administrative
    NULL,                          -- _author_user (operação técnica)
    NULL,                          -- _author_person
    NULL,                          -- _engagement
    NULL,                          -- _policy_id
    NULL                           -- _policy_version
  );
END
$label$;
