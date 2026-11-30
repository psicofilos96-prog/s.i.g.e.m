-- 0639 — A planilha DP é restrita à Administração Geral, mesmo quando outros setores
-- possuem a capacidade genérica de importar dados para seus próprios módulos.

-- A autorização de contas setoriais vem de sector_station_rules, não da política
-- de atuações individuais. Versiona o escopo de rede do CIECE e o escopo escolar
-- da Secretaria, além da permissão DP exclusiva da Administração Geral.

-- Contas setoriais não possuem atuação individual. Preserve o principal setorial
-- como autor do lote/evento, sem inventar um engagement_id para satisfazer o legado.
ALTER TABLE public.import_batches ALTER COLUMN operator_engagement DROP NOT NULL;
ALTER TABLE public.import_batches ADD COLUMN operator_principal uuid REFERENCES public.institutional_sector_principals(id) ON DELETE RESTRICT;
ALTER TABLE public.import_batches ADD CONSTRAINT import_batches_actor_context_check
  CHECK (operator_engagement IS NOT NULL OR operator_principal IS NOT NULL);
ALTER TABLE public.import_batch_events ALTER COLUMN actor_engagement DROP NOT NULL;
ALTER TABLE public.import_batch_events ADD COLUMN actor_principal uuid REFERENCES public.institutional_sector_principals(id) ON DELETE RESTRICT;
ALTER TABLE public.import_batch_events ADD CONSTRAINT import_batch_events_actor_context_check
  CHECK (actor_engagement IS NOT NULL OR actor_principal IS NOT NULL);
INSERT INTO public.sector_station_rule_versions(rules_version,status,valid_from,decision_ref)
VALUES (8,'homologated',DATE '2026-11-30','decisao-proprietario-2026-11-30-associacao-servidores-dp');
INSERT INTO public.sector_station_rules(rules_version,station_code,capability_id,decision_ref)
SELECT 8,station_code,capability_id,'decisao-proprietario-2026-11-30-associacao-servidores-dp'
FROM public.sector_station_rules WHERE rules_version=7;
INSERT INTO public.sector_station_rules(rules_version,station_code,capability_id,decision_ref)
VALUES
 (8,'ciece','localizar-servidor-por-identificador','decisao-proprietario-2026-11-30-associacao-servidores-dp'),
 (8,'ciece','vincular-servidor-a-unidade','decisao-proprietario-2026-11-30-associacao-servidores-dp'),
 (8,'secretaria_escolar','vincular-servidor-a-unidade','decisao-proprietario-2026-11-30-associacao-servidores-dp'),
 (8,'administracao_geral','vincular-servidor-a-unidade','decisao-proprietario-2026-11-30-associacao-servidores-dp'),
 (8,'administracao_geral','gerir-importacao-de-servidores-dp','decisao-proprietario-2026-11-30-associacao-servidores-dp');

CREATE OR REPLACE FUNCTION public.assert_dp_staff_import_authority(_adapter_id text)
RETURNS void
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $fn$
BEGIN
  IF _adapter_id='dp-quadro-funcional'
     AND NOT public.has_network_capability('gerir-importacao-de-servidores-dp') THEN
    RAISE EXCEPTION 'import:dp-staff-capability-required';
  END IF;
END $fn$;
REVOKE ALL ON FUNCTION public.assert_dp_staff_import_authority(text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.stage_import_batch(
  _adapter_id text,_adapter_version integer,_source_name text,_source_sha256 text,
  _rows jsonb,_reprocesses_id uuid,_source_ref text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE g uuid; principal uuid; existing uuid; new_id uuid; r jsonb; staged text; adopted jsonb;
BEGIN
  g := public.import_grant();
  principal := public.current_principal_id(CURRENT_DATE);
  PERFORM public.assert_dp_staff_import_authority(_adapter_id);
  IF _rows IS NULL OR jsonb_typeof(_rows) <> 'array' OR jsonb_array_length(_rows) = 0 THEN RAISE EXCEPTION 'import:rows-required'; END IF;
  IF jsonb_array_length(_rows) > 20000 THEN RAISE EXCEPTION 'import:too-many-rows'; END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext('imp:' || _adapter_id || ':' || coalesce(_source_sha256,'')));
  SELECT jsonb_agg(a.id ORDER BY a.executed_at) INTO adopted FROM public.import_technical_adoptions a WHERE a.source_sha256 = _source_sha256;
  IF adopted IS NOT NULL THEN
    RETURN jsonb_build_object('id', NULL, 'already_staged', false, 'adopted_technical_import', true, 'adoption_ids', adopted, 'dry_run_only', true);
  END IF;
  IF _reprocesses_id IS NULL THEN
    SELECT id INTO existing FROM public.import_batches
     WHERE adapter_id = _adapter_id AND adapter_version = _adapter_version AND source_sha256 = _source_sha256 AND reprocesses_id IS NULL;
    IF existing IS NOT NULL THEN RETURN jsonb_build_object('id', existing, 'already_staged', true); END IF;
  ELSIF NOT EXISTS (SELECT 1 FROM public.import_batches WHERE id = _reprocesses_id AND adapter_id = _adapter_id) THEN
    RAISE EXCEPTION 'import:batch-not-found';
  END IF;
  staged := pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(_rows::text, 'UTF8')), 'hex');
  INSERT INTO public.import_batches(adapter_id, adapter_version, source_name, source_sha256, staged_sha256, row_count,
    reprocesses_id, source_ref, operator, operator_person, operator_engagement, operator_principal)
  VALUES (_adapter_id, _adapter_version, pg_catalog.btrim(_source_name), _source_sha256, staged, jsonb_array_length(_rows),
    _reprocesses_id, nullif(pg_catalog.btrim(_source_ref), ''), auth.uid(), public.current_person_id(), g, principal)
  RETURNING id INTO new_id;
  FOR r IN SELECT * FROM jsonb_array_elements(_rows) LOOP
    INSERT INTO public.import_batch_rows(batch_id, line_ref, raw, normalized, identity_key, outcome, reasons)
    VALUES (new_id, r ->> 'line_ref', coalesce(r -> 'raw', '{}'::jsonb), r -> 'normalized', r ->> 'identity_key',
      r ->> 'outcome', coalesce(ARRAY(SELECT jsonb_array_elements_text(r -> 'reasons')), '{}'));
  END LOOP;
  RETURN jsonb_build_object('id', new_id, 'already_staged', false, 'staged_sha256', staged);
END $$;

CREATE OR REPLACE FUNCTION public.import_batches_list()
RETURNS TABLE(
 id uuid,adapter_id text,adapter_version integer,source_name text,source_sha256 text,staged_sha256 text,
 row_count integer,reprocesses_id uuid,source_ref text,operator_person text,received_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
  PERFORM public.import_grant();
  RETURN QUERY
  SELECT b.id,b.adapter_id,b.adapter_version,b.source_name,b.source_sha256,b.staged_sha256,b.row_count,
    b.reprocesses_id,b.source_ref,b.operator_person,b.received_at
  FROM public.import_batches b
  WHERE b.adapter_id<>'dp-quadro-funcional'
     OR public.has_network_capability('gerir-importacao-de-servidores-dp')
  ORDER BY b.received_at DESC;
END $$;

CREATE OR REPLACE FUNCTION public.import_batch_detail(_batch_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE adapter text;
BEGIN
  PERFORM public.import_grant();
  SELECT b.adapter_id INTO adapter FROM public.import_batches b WHERE b.id=_batch_id;
  IF adapter IS NULL THEN RAISE EXCEPTION 'import:batch-not-found'; END IF;
  PERFORM public.assert_dp_staff_import_authority(adapter);
  RETURN jsonb_build_object(
    'rows',coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.line_ref) FROM public.import_batch_rows r WHERE r.batch_id=_batch_id),'[]'::jsonb),
    'events',coalesce((SELECT jsonb_agg(jsonb_build_object('id',e.id,'row_id',e.row_id,'kind',e.kind,'canonical_ref',e.canonical_ref,
      'detail',e.detail,'actor',e.actor,'actor_engagement',e.actor_engagement,'actor_principal',e.actor_principal,'recorded_at',e.recorded_at) ORDER BY e.recorded_at) FROM public.import_batch_events e WHERE e.batch_id=_batch_id),'[]'::jsonb)
  );
END $$;

CREATE OR REPLACE FUNCTION public.record_import_event(
  _batch_id uuid,_row_id uuid,_kind text,_canonical_ref text,_detail text
)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE g uuid; principal uuid; rw record; new_id uuid; adapter text;
BEGIN
  g := public.import_grant();
  principal := public.current_principal_id(CURRENT_DATE);
  SELECT b.adapter_id INTO adapter FROM public.import_batches b WHERE b.id=_batch_id;
  IF adapter IS NULL THEN RAISE EXCEPTION 'import:batch-not-found'; END IF;
  PERFORM public.assert_dp_staff_import_authority(adapter);
  IF _kind NOT IN ('confirmacao','aplicada','falhou','compensacao','descartado') THEN RAISE EXCEPTION 'import:kind-invalid'; END IF;
  IF _kind IN ('aplicada','falhou','compensacao') THEN
    SELECT * INTO rw FROM public.import_batch_rows WHERE id=_row_id AND batch_id=_batch_id;
    IF rw.id IS NULL THEN RAISE EXCEPTION 'import:row-not-found'; END IF;
    IF rw.outcome <> 'valida' THEN RAISE EXCEPTION 'import:row-not-applicable'; END IF;
    IF NOT EXISTS (SELECT 1 FROM public.import_batch_events WHERE batch_id=_batch_id AND kind='confirmacao') THEN
      RAISE EXCEPTION 'import:confirmation-required'; END IF;
    IF _kind='compensacao' AND NOT EXISTS (SELECT 1 FROM public.import_batch_events WHERE row_id=_row_id AND kind='aplicada') THEN
      RAISE EXCEPTION 'import:nothing-to-compensate'; END IF;
    IF _kind='aplicada' AND EXISTS (SELECT 1 FROM public.import_batch_events WHERE row_id=_row_id AND kind='aplicada') THEN
      RAISE EXCEPTION 'import:row-already-applied'; END IF;
  ELSIF _row_id IS NOT NULL THEN RAISE EXCEPTION 'import:row-not-allowed';
  END IF;
  INSERT INTO public.import_batch_events(batch_id,row_id,kind,canonical_ref,detail,actor,actor_engagement,actor_principal)
  VALUES (_batch_id,_row_id,_kind,nullif(pg_catalog.btrim(_canonical_ref),''),nullif(pg_catalog.btrim(_detail),''),auth.uid(),g,principal)
  RETURNING id INTO new_id;
  RETURN jsonb_build_object('id',new_id);
END $$;
