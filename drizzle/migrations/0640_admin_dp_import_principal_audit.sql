-- 0640 — autoria de importações por principal setorial e exclusão do CIECE da Central.
-- Administração Geral pode operar como atuação humana ou conta setorial; ambos os casos
-- deixam autoria explícita, sem inventar pessoa/engagement para uma conta de setor.
-- CIECE conserva o vínculo de servidores em rede, mas não recebe importação genérica nem DP.

DO $guard$
BEGIN
  IF public.current_sector_rules_version(current_date) <> 8 THEN
    RAISE EXCEPTION 'import-authority:sector-rules-v8-not-current';
  END IF;
  IF EXISTS (SELECT 1 FROM public.sector_station_rule_versions WHERE rules_version=9) THEN
    RAISE EXCEPTION 'import-authority:sector-rules-v9-already-exists';
  END IF;
END
$guard$;

ALTER TABLE public.import_batches
  ADD COLUMN operator_principal_id uuid REFERENCES public.institutional_sector_principals(id);
ALTER TABLE public.import_batches
  ALTER COLUMN operator_engagement DROP NOT NULL;
ALTER TABLE public.import_batches
  ADD CONSTRAINT import_batches_authority_xor
  CHECK (pg_catalog.num_nonnulls(operator_engagement,operator_principal_id)=1);
CREATE INDEX import_batches_operator_principal_idx
  ON public.import_batches(operator_principal_id)
  WHERE operator_principal_id IS NOT NULL;

ALTER TABLE public.import_batch_events
  ADD COLUMN actor_principal_id uuid REFERENCES public.institutional_sector_principals(id);
ALTER TABLE public.import_batch_events
  ALTER COLUMN actor_engagement DROP NOT NULL;
ALTER TABLE public.import_batch_events
  ADD CONSTRAINT import_batch_events_authority_xor
  CHECK (pg_catalog.num_nonnulls(actor_engagement,actor_principal_id)=1);
CREATE INDEX import_batch_events_actor_principal_idx
  ON public.import_batch_events(actor_principal_id)
  WHERE actor_principal_id IS NOT NULL;

COMMENT ON COLUMN public.import_batches.operator_principal_id IS
  'Principal setorial que recebeu o lote; mutuamente exclusivo com operator_engagement.';
COMMENT ON COLUMN public.import_batch_events.actor_principal_id IS
  'Principal setorial que registrou o evento; mutuamente exclusivo com actor_engagement.';

INSERT INTO public.sector_station_rule_versions(rules_version,status,valid_from,decision_ref)
VALUES (9,'homologated',DATE '2026-11-30','decisao-proprietario-2026-11-30-ciece-sem-importacao-dp');
INSERT INTO public.sector_station_rules(rules_version,station_code,capability_id,decision_ref)
SELECT 9,station_code,capability_id,'decisao-proprietario-2026-11-30-ciece-sem-importacao-dp'
FROM public.sector_station_rules
WHERE rules_version=8
  AND NOT (station_code='ciece' AND capability_id='gerir-importacao-de-dados');

CREATE OR REPLACE FUNCTION public.import_grant() RETURNS uuid
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $fn$
DECLARE g uuid;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'session-required'; END IF;
  SELECT c.engagement_id INTO g
  FROM public.effective_scope_capabilities(CURRENT_DATE) c
  WHERE c.capability_id='gerir-importacao-de-dados'
    AND (c.policy_id IS NOT NULL OR (c.engagement_id IS NULL AND public.current_principal_id(CURRENT_DATE) IS NOT NULL))
    AND c.scope_level='rede'
  ORDER BY c.policy_version DESC,c.engagement_id
  LIMIT 1;
  IF g IS NULL AND NOT (FOUND AND public.current_principal_id(CURRENT_DATE) IS NOT NULL) THEN
    RAISE EXCEPTION 'capability:gerir-importacao-de-dados';
  END IF;
  RETURN g;
END
$fn$;

CREATE OR REPLACE FUNCTION public.stage_import_batch(
  _adapter_id text,_adapter_version integer,_source_name text,_source_sha256 text,
  _rows jsonb,_reprocesses_id uuid,_source_ref text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  g uuid;
  principal uuid;
  existing uuid;
  new_id uuid;
  r jsonb;
  staged text;
  adopted jsonb;
BEGIN
  g := public.import_grant();
  IF g IS NULL THEN principal := public.current_principal_id(CURRENT_DATE); END IF;
  IF pg_catalog.num_nonnulls(g,principal)<>1 THEN
    RAISE EXCEPTION 'import:author-required';
  END IF;
  PERFORM public.assert_dp_staff_import_authority(_adapter_id);
  IF _rows IS NULL OR jsonb_typeof(_rows)<>'array' OR jsonb_array_length(_rows)=0 THEN
    RAISE EXCEPTION 'import:rows-required';
  END IF;
  IF jsonb_array_length(_rows)>20000 THEN RAISE EXCEPTION 'import:too-many-rows'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('imp:'||_adapter_id||':'||coalesce(_source_sha256,'')));
  SELECT jsonb_agg(a.id ORDER BY a.executed_at) INTO adopted
  FROM public.import_technical_adoptions a WHERE a.source_sha256=_source_sha256;
  IF adopted IS NOT NULL THEN
    RETURN jsonb_build_object('id',NULL,'already_staged',false,'adopted_technical_import',true,
      'adoption_ids',adopted,'dry_run_only',true);
  END IF;
  IF _reprocesses_id IS NULL THEN
    SELECT id INTO existing FROM public.import_batches
    WHERE adapter_id=_adapter_id AND adapter_version=_adapter_version
      AND source_sha256=_source_sha256 AND reprocesses_id IS NULL;
    IF existing IS NOT NULL THEN RETURN jsonb_build_object('id',existing,'already_staged',true); END IF;
  ELSIF NOT EXISTS (
    SELECT 1 FROM public.import_batches WHERE id=_reprocesses_id AND adapter_id=_adapter_id
  ) THEN
    RAISE EXCEPTION 'import:batch-not-found';
  END IF;
  staged := pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(_rows::text,'UTF8')),'hex');
  INSERT INTO public.import_batches(
    adapter_id,adapter_version,source_name,source_sha256,staged_sha256,row_count,
    reprocesses_id,source_ref,operator,operator_person,operator_engagement,operator_principal_id
  ) VALUES (
    _adapter_id,_adapter_version,pg_catalog.btrim(_source_name),_source_sha256,staged,
    jsonb_array_length(_rows),_reprocesses_id,nullif(pg_catalog.btrim(_source_ref),''),
    auth.uid(),CASE WHEN principal IS NULL THEN public.current_person_id()::text ELSE NULL END,g,principal
  ) RETURNING id INTO new_id;
  FOR r IN SELECT * FROM jsonb_array_elements(_rows) LOOP
    INSERT INTO public.import_batch_rows(batch_id,line_ref,raw,normalized,identity_key,outcome,reasons)
    VALUES (
      new_id,r->>'line_ref',coalesce(r->'raw','{}'::jsonb),r->'normalized',r->>'identity_key',
      r->>'outcome',coalesce(ARRAY(SELECT jsonb_array_elements_text(r->'reasons')),'{}')
    );
  END LOOP;
  RETURN jsonb_build_object('id',new_id,'already_staged',false,'staged_sha256',staged);
END $$;

CREATE OR REPLACE FUNCTION public.record_import_event(
  _batch_id uuid,_row_id uuid,_kind text,_canonical_ref text,_detail text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE
  g uuid;
  principal uuid;
  rw record;
  new_id uuid;
  adapter text;
BEGIN
  g := public.import_grant();
  IF g IS NULL THEN principal := public.current_principal_id(CURRENT_DATE); END IF;
  IF pg_catalog.num_nonnulls(g,principal)<>1 THEN
    RAISE EXCEPTION 'import:author-required';
  END IF;
  SELECT b.adapter_id INTO adapter FROM public.import_batches b WHERE b.id=_batch_id;
  IF adapter IS NULL THEN RAISE EXCEPTION 'import:batch-not-found'; END IF;
  PERFORM public.assert_dp_staff_import_authority(adapter);
  IF _kind NOT IN ('confirmacao','aplicada','falhou','compensacao','descartado') THEN
    RAISE EXCEPTION 'import:kind-invalid';
  END IF;
  IF _kind IN ('aplicada','falhou','compensacao') THEN
    SELECT * INTO rw FROM public.import_batch_rows WHERE id=_row_id AND batch_id=_batch_id;
    IF rw.id IS NULL THEN RAISE EXCEPTION 'import:row-not-found'; END IF;
    IF rw.outcome<>'valida' THEN RAISE EXCEPTION 'import:row-not-applicable'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.import_batch_events WHERE batch_id=_batch_id AND kind='confirmacao') THEN
      RAISE EXCEPTION 'import:confirmation-required';
    END IF;
    IF _kind='compensacao' AND NOT EXISTS (
      SELECT 1 FROM public.import_batch_events WHERE row_id=_row_id AND kind='aplicada'
    ) THEN RAISE EXCEPTION 'import:nothing-to-compensate'; END IF;
    IF _kind='aplicada' AND EXISTS (
      SELECT 1 FROM public.import_batch_events WHERE row_id=_row_id AND kind='aplicada'
    ) THEN RAISE EXCEPTION 'import:row-already-applied'; END IF;
  ELSIF _row_id IS NOT NULL THEN
    RAISE EXCEPTION 'import:row-not-allowed';
  END IF;
  INSERT INTO public.import_batch_events(
    batch_id,row_id,kind,canonical_ref,detail,actor,actor_engagement,actor_principal_id
  ) VALUES (
    _batch_id,_row_id,_kind,nullif(pg_catalog.btrim(_canonical_ref),''),
    nullif(pg_catalog.btrim(_detail),''),auth.uid(),g,principal
  ) RETURNING id INTO new_id;
  RETURN jsonb_build_object('id',new_id);
END $$;

REVOKE ALL ON FUNCTION public.import_grant() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.stage_import_batch(text,integer,text,text,jsonb,uuid,text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.stage_import_batch(text,integer,text,text,jsonb,uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.record_import_event(uuid,uuid,text,text,text) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.record_import_event(uuid,uuid,text,text,text) TO authenticated;
