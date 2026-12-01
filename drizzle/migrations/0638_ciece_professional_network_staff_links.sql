-- 0638 — Política de capacidades v9: associação de servidor e importação DP sob escopos explícitos.
-- Administração importa a planilha DP e é a única com importação genérica; CIECE vincula em rede; Secretaria vincula na própria escola.
-- A atuação DP legada sai da política vigente, preservando a versão histórica para auditoria.

INSERT INTO public.sigem_capability_catalog(capability_id,origin)
VALUES ('vincular-servidor-a-unidade','decisao-do-proprietario-2026-11-30')
ON CONFLICT (capability_id) DO NOTHING;
INSERT INTO public.sigem_capability_catalog(capability_id,origin)
VALUES ('gerir-importacao-de-servidores-dp','decisao-do-proprietario-2026-11-30')
ON CONFLICT (capability_id) DO NOTHING;
INSERT INTO public.sigem_master_reserved_capabilities(capability_id,origin,decided_on)
VALUES
 ('vincular-servidor-a-unidade','decisao-do-proprietario',DATE '2026-11-30'),
 ('gerir-importacao-de-servidores-dp','decisao-do-proprietario',DATE '2026-11-30'),
 -- Sem detentor setorial na v9: importação genérica e registro funcional (após saída do DP legado)
 -- ficam só com a Administração Geral; sem reserva, a homologação recusa como master-only-capability.
 ('gerir-importacao-de-dados','decisao-do-proprietario',DATE '2026-11-30'),
 ('manter-registro-funcional','decisao-do-proprietario',DATE '2026-11-30')
ON CONFLICT (capability_id) DO NOTHING;

DO $migration$
DECLARE
  base_policy uuid;
  new_policy uuid := gen_random_uuid();
  base_count integer;
  copied_count integer;
  added_count integer;
  issue text;
BEGIN
  SELECT p.id INTO base_policy
  FROM public.capability_policies p
  WHERE p.logical_policy_id='politica-capacidades-diario'
    AND p.version=8 AND p.status='homologated'
    AND NOT EXISTS (
      SELECT 1 FROM public.capability_policies successor
      WHERE successor.supersedes_version_id=p.id AND successor.status='homologated'
    )
  FOR UPDATE;
  IF base_policy IS NULL OR EXISTS (
    SELECT 1 FROM public.capability_policies
    WHERE logical_policy_id='politica-capacidades-diario' AND version>8
  ) THEN
    RAISE EXCEPTION 'staff-link:policy-v8-not-current-head';
  END IF;

  SELECT count(*) INTO base_count
  FROM public.capability_policy_rules WHERE policy_id=base_policy;
  IF base_count<1 THEN RAISE EXCEPTION 'staff-link:policy-v8-empty'; END IF;

  INSERT INTO public.capability_policies(
    id,logical_policy_id,version,supersedes_version_id,status
  ) VALUES (new_policy,'politica-capacidades-diario',9,base_policy,'draft');

  INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
  SELECT new_policy,r.engagement_kind_id,r.capability_id,r.scope_dimensions
  FROM public.capability_policy_rules r
  WHERE r.policy_id=base_policy
    AND r.engagement_kind_id<>'rh-profissionais-da-rede'
;
  GET DIAGNOSTICS copied_count=ROW_COUNT;

  INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
  VALUES
    (new_policy,'administrador-geral-do-sigem','gerir-importacao-de-dados',ARRAY['network']::text[]),
    (new_policy,'administrador-geral-do-sigem','vincular-servidor-a-unidade',ARRAY['network']::text[]),
    (new_policy,'administrador-geral-do-sigem','gerir-importacao-de-servidores-dp',ARRAY['network']::text[]),
    (new_policy,'secretaria-escolar','vincular-servidor-a-unidade',ARRAY['school']::text[]),
    (new_policy,'ciece-estatistica','localizar-servidor-por-identificador',ARRAY['network']::text[]),
    (new_policy,'ciece-estatistica','vincular-servidor-a-unidade',ARRAY['network']::text[]),
    (new_policy,'ciece-auditoria-coordenacao','localizar-servidor-por-identificador',ARRAY['network']::text[]),
    (new_policy,'ciece-auditoria-coordenacao','vincular-servidor-a-unidade',ARRAY['network']::text[]);
  GET DIAGNOSTICS added_count=ROW_COUNT;
  IF added_count<>8 THEN RAISE EXCEPTION 'staff-link:policy-v9-rule-count'; END IF;
  IF (SELECT count(*) FROM public.capability_policy_rules WHERE policy_id=new_policy)<>copied_count+added_count THEN
    RAISE EXCEPTION 'staff-link:policy-v9-copy-count';
  END IF;

  issue:=public.capability_policy_homologation_issues(new_policy,DATE '2026-11-30');
  IF issue IS NOT NULL THEN RAISE EXCEPTION 'staff-link:policy-v9-homologation:%',issue; END IF;

  UPDATE public.capability_policies
  SET status='homologated',valid_from=DATE '2026-11-30',homologated_at=now(),
      homologation_origin='decisao-do-proprietario'
  WHERE id=new_policy;
END
$migration$;
