\set ON_ERROR_STOP on
BEGIN;

DO $policy$
DECLARE
  v9 uuid;
  v10 uuid;
BEGIN
  SELECT id INTO v9
  FROM public.capability_policies
  WHERE logical_policy_id='politica-capacidades-diario'
    AND version=9 AND status='homologated';

  SELECT id INTO v10
  FROM public.capability_policies
  WHERE logical_policy_id='politica-capacidades-diario'
    AND version=10 AND status='homologated'
    AND NOT EXISTS (
      SELECT 1 FROM public.capability_policies s
      WHERE s.supersedes_version_id=capability_policies.id
        AND s.status='homologated'
    );

  IF v9 IS NULL OR v10 IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM public.capability_policies
       WHERE id=v10 AND supersedes_version_id=v9
         AND homologation_origin='decisao-do-proprietario'
         AND valid_from=DATE '2026-12-01'
     ) THEN
    RAISE EXCEPTION 'functional-v10-test:policy-head-or-lineage-invalid';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.capability_policy_rules
    WHERE policy_id=v10
      AND engagement_kind_id='administrador-geral-do-sigem'
      AND capability_id='manter-registro-funcional'
      AND scope_dimensions=ARRAY['network']::text[]
  ) OR EXISTS (
    SELECT 1 FROM public.capability_policy_rules
    WHERE policy_id=v10
      AND engagement_kind_id<>'administrador-geral-do-sigem'
      AND capability_id='manter-registro-funcional'
  ) THEN
    RAISE EXCEPTION 'functional-v10-test:capability-not-exclusive-to-general-admin';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.capability_policy_rules old
    WHERE old.policy_id=v9
      AND NOT EXISTS (
        SELECT 1 FROM public.capability_policy_rules fresh
        WHERE fresh.policy_id=v10
          AND fresh.engagement_kind_id=old.engagement_kind_id
          AND fresh.capability_id=old.capability_id
          AND fresh.scope_dimensions=old.scope_dimensions
      )
  ) THEN
    RAISE EXCEPTION 'functional-v10-test:policy-v9-rules-not-preserved';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.sigem_master_reserved_capabilities
    WHERE capability_id='manter-registro-funcional'
  ) OR NOT EXISTS (
    SELECT 1 FROM public.sigem_capability_catalog
    WHERE capability_id='manter-registro-funcional'
  ) THEN
    RAISE EXCEPTION 'functional-v10-test:capability-catalog-or-reservation-missing';
  END IF;

  IF public.current_sector_rules_version(DATE '2026-12-01')<>10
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
    RAISE EXCEPTION 'functional-v10-test:station-capability-not-exclusive-to-admin';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.sector_station_rules old
    WHERE old.rules_version=9
      AND NOT EXISTS (
        SELECT 1 FROM public.sector_station_rules fresh
        WHERE fresh.rules_version=10
          AND fresh.station_code=old.station_code
          AND fresh.capability_id=old.capability_id
      )
  ) THEN
    RAISE EXCEPTION 'functional-v10-test:station-v9-rules-not-preserved';
  END IF;
END
$policy$;

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
SELECT set_config('app.principal_id','cccccccc-cccc-cccc-cccc-cccccccccccc',true);
SELECT set_config('app.network_allowed','false',true);

DO $access$
BEGIN
  IF public.has_network_capability('manter-registro-funcional') THEN
    RAISE EXCEPTION 'functional-v10-test:ciece-gained-functional-write';
  END IF;

  PERFORM set_config('request.jwt.claim.sub','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',true);
  PERFORM set_config('app.principal_id','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',true);
  IF public.has_network_capability('manter-registro-funcional') THEN
    RAISE EXCEPTION 'functional-v10-test:secretariat-gained-functional-write';
  END IF;

  PERFORM set_config('request.jwt.claim.sub','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  PERFORM set_config('app.principal_id','dddddddd-dddd-dddd-dddd-dddddddddddd',true);
  IF NOT public.has_network_capability('manter-registro-funcional') THEN
    RAISE EXCEPTION 'functional-v10-test:admin-station-write-denied';
  END IF;

  -- A atuação humana da Administração Geral recebe a mesma capability em rede.
  PERFORM set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',true);
  PERFORM set_config('app.principal_id','',true);
  PERFORM set_config('app.person_id','22222222-2222-2222-2222-222222222222',true);
  PERFORM set_config('app.network_allowed','true',true);
  IF NOT public.has_network_capability('manter-registro-funcional') THEN
    RAISE EXCEPTION 'functional-v10-test:admin-engagement-write-denied';
  END IF;
END
$access$;

RESET ROLE;
ROLLBACK;
