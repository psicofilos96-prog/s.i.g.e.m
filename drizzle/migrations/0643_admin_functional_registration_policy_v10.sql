-- 0643 — Política v10: registro funcional reservado à Administração Geral.
-- Preserva integralmente a v9; concede escrita somente em rede à Administração Geral,
-- tanto por atuação institucional quanto pela conta principal da estação administrativa.
-- CIECE, Secretaria Escolar e demais setores não recebem esta capacidade.

DO $preflight$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.sigem_master_reserved_capabilities
    WHERE capability_id='manter-registro-funcional'
  ) THEN
    RAISE EXCEPTION 'functional-v10:master-reservation-missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.capability_policies p
    WHERE p.logical_policy_id='politica-capacidades-diario'
      AND p.version=9 AND p.status='homologated'
      AND NOT EXISTS (
        SELECT 1 FROM public.capability_policies s
        WHERE s.supersedes_version_id=p.id AND s.status='homologated'
      )
  ) THEN
    RAISE EXCEPTION 'functional-v10:policy-v9-not-current-head';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.sector_station_rule_versions
    WHERE rules_version=9 AND status='homologated'
      AND NOT EXISTS (
        SELECT 1 FROM public.sector_station_rule_versions s
        WHERE s.rules_version>9 AND s.status='homologated'
      )
  ) THEN
    RAISE EXCEPTION 'functional-v10:station-rules-v9-not-current-head';
  END IF;
END
$preflight$;

-- O catálogo é append-only; a capability já existia no writer L38 e na reserva da v9.
INSERT INTO public.sigem_capability_catalog(capability_id,origin)
VALUES ('manter-registro-funcional','decisao-do-proprietario-2026-12-01')
ON CONFLICT (capability_id) DO NOTHING;

DO $policy$
DECLARE
  base_policy uuid;
  new_policy uuid := gen_random_uuid();
  copied_count integer;
  added_count integer;
  issue text;
BEGIN
  SELECT p.id INTO base_policy
  FROM public.capability_policies p
  WHERE p.logical_policy_id='politica-capacidades-diario'
    AND p.version=9 AND p.status='homologated'
    AND NOT EXISTS (
      SELECT 1 FROM public.capability_policies s
      WHERE s.supersedes_version_id=p.id AND s.status='homologated'
    )
  FOR UPDATE;

  INSERT INTO public.capability_policies(
    id,logical_policy_id,version,supersedes_version_id,status
  ) VALUES (
    new_policy,'politica-capacidades-diario',10,base_policy,'draft'
  );

  INSERT INTO public.capability_policy_rules(
    policy_id,engagement_kind_id,capability_id,scope_dimensions
  )
  SELECT new_policy,r.engagement_kind_id,r.capability_id,r.scope_dimensions
  FROM public.capability_policy_rules r
  WHERE r.policy_id=base_policy;
  GET DIAGNOSTICS copied_count=ROW_COUNT;

  INSERT INTO public.capability_policy_rules(
    policy_id,engagement_kind_id,capability_id,scope_dimensions
  )
  SELECT new_policy,'administrador-geral-do-sigem',
    'manter-registro-funcional',ARRAY['network']::text[]
  WHERE NOT EXISTS (
    SELECT 1 FROM public.capability_policy_rules r
    WHERE r.policy_id=new_policy
      AND r.engagement_kind_id='administrador-geral-do-sigem'
      AND r.capability_id='manter-registro-funcional'
      AND r.scope_dimensions=ARRAY['network']::text[]
  );
  GET DIAGNOSTICS added_count=ROW_COUNT;

  IF copied_count < 1
     OR (SELECT count(*) FROM public.capability_policy_rules WHERE policy_id=new_policy)<>copied_count+added_count
     OR EXISTS (
       SELECT 1 FROM public.capability_policy_rules r
       WHERE r.policy_id=new_policy
         AND r.engagement_kind_id<>'administrador-geral-do-sigem'
         AND r.capability_id='manter-registro-funcional'
     )
     OR EXISTS (
       SELECT 1 FROM public.capability_policy_rules r
       WHERE r.policy_id=new_policy
         AND r.engagement_kind_id='administrador-geral-do-sigem'
         AND r.capability_id='manter-registro-funcional'
         AND r.scope_dimensions<>ARRAY['network']::text[]
     )
     OR EXISTS (
       SELECT 1 FROM public.capability_policy_rules old
       WHERE old.policy_id=base_policy
         AND NOT EXISTS (
           SELECT 1 FROM public.capability_policy_rules fresh
           WHERE fresh.policy_id=new_policy
             AND fresh.engagement_kind_id=old.engagement_kind_id
             AND fresh.capability_id=old.capability_id
             AND fresh.scope_dimensions=old.scope_dimensions
         )
     ) THEN
    RAISE EXCEPTION 'functional-v10:policy-shape-divergent';
  END IF;

  issue:=public.capability_policy_homologation_issues(new_policy,DATE '2026-12-01');
  IF issue IS NOT NULL THEN
    RAISE EXCEPTION 'functional-v10:policy-homologation:%',issue;
  END IF;

  UPDATE public.capability_policies
  SET status='homologated',valid_from=DATE '2026-12-01',
      homologated_at=now(),homologation_act_ref=NULL,
      homologation_origin='decisao-do-proprietario'
  WHERE id=new_policy;
END
$policy$;

-- Contas principais setoriais usam a matriz própria de estações, não a política de atuações.
-- A versão nova preserva todas as regras v9 e acrescenta a capability apenas à Administração Geral.
DO $stations$
DECLARE
  copied_count integer;
  added_count integer;
  new_count integer;
BEGIN
  INSERT INTO public.sector_station_rule_versions(
    rules_version,status,valid_from,decision_ref
  ) VALUES (
    10,'homologated',DATE '2026-12-01',
    'decisao-proprietario-2026-12-01-registro-funcional-admin-geral'
  );

  INSERT INTO public.sector_station_rules(
    rules_version,station_code,capability_id,decision_ref
  )
  SELECT 10,r.station_code,r.capability_id,
         'decisao-proprietario-2026-12-01-registro-funcional-admin-geral'
  FROM public.sector_station_rules r
  WHERE r.rules_version=9;
  GET DIAGNOSTICS copied_count=ROW_COUNT;

  INSERT INTO public.sector_station_rules(
    rules_version,station_code,capability_id,decision_ref
  ) VALUES (
    10,'administracao_geral','manter-registro-funcional',
    'decisao-proprietario-2026-12-01-registro-funcional-admin-geral'
  )
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS added_count=ROW_COUNT;

  SELECT count(*) INTO new_count
  FROM public.sector_station_rules WHERE rules_version=10;

  IF new_count<>copied_count+added_count
     OR EXISTS (
       SELECT 1 FROM public.sector_station_rules
       WHERE rules_version=10
         AND capability_id='manter-registro-funcional'
         AND station_code<>'administracao_geral'
     )
     OR NOT EXISTS (
       SELECT 1 FROM public.sector_station_rules
       WHERE rules_version=10
         AND station_code='administracao_geral'
         AND capability_id='manter-registro-funcional'
     )
     OR EXISTS (
       SELECT 1 FROM public.sector_station_rules
       WHERE rules_version=9
         AND (station_code,capability_id) NOT IN (
           SELECT station_code,capability_id
           FROM public.sector_station_rules WHERE rules_version=10
         )
     ) THEN
    RAISE EXCEPTION 'functional-v10:station-rules-shape-divergent';
  END IF;
END
$stations$;

DO $verify$
DECLARE verified_policy_id uuid;
BEGIN
  SELECT id INTO verified_policy_id
  FROM public.capability_policies
  WHERE logical_policy_id='politica-capacidades-diario'
    AND version=10 AND status='homologated';

  IF verified_policy_id IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.capability_policy_rules r
       WHERE r.policy_id=verified_policy_id
         AND engagement_kind_id='administrador-geral-do-sigem'
         AND capability_id='manter-registro-funcional'
         AND scope_dimensions=ARRAY['network']::text[]
     )
     OR EXISTS (
       SELECT 1 FROM public.capability_policy_rules r
       WHERE r.policy_id=verified_policy_id
         AND engagement_kind_id<>'administrador-geral-do-sigem'
         AND capability_id='manter-registro-funcional'
     )
     OR public.current_sector_rules_version(DATE '2026-12-01')<>10
     OR NOT EXISTS (
       SELECT 1 FROM public.sector_station_rules
       WHERE rules_version=10
         AND station_code='administracao_geral'
         AND capability_id='manter-registro-funcional'
     )
     OR EXISTS (
       SELECT 1 FROM public.sector_station_rules
       WHERE rules_version=10
         AND station_code<>'administracao_geral'
         AND capability_id='manter-registro-funcional'
     ) THEN
    RAISE EXCEPTION 'functional-v10:verification-failed';
  END IF;
END
$verify$;
