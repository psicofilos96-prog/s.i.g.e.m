-- 0638 — CIECE recebe autonomia de rede para localizar e vincular servidores.
-- A versão homologada é uma decisão explícita do proprietário: Secretaria atua na escola;
-- CIECE atua em toda a rede. O perfil legado de DP é removido da política vigente.
DO $migration$
DECLARE
  previous_policy record;
  new_policy_id uuid := '63800000-0638-4638-8638-063800000001';
BEGIN
  SELECT p.id,p.version INTO previous_policy
  FROM public.capability_policies p
  WHERE p.logical_policy_id='politica-capacidades-diario'
    AND p.status='homologated'
    AND NOT EXISTS (
      SELECT 1 FROM public.capability_policies successor
      WHERE successor.supersedes_version_id=p.id AND successor.status='homologated'
    )
  ORDER BY p.version DESC
  LIMIT 1;

  IF previous_policy.id IS NULL THEN
    RAISE EXCEPTION 'policy:current-homologated-version-not-found';
  END IF;
  IF previous_policy.version <> 8 THEN
    RAISE EXCEPTION 'policy:unexpected-base-version:%',previous_policy.version;
  END IF;
  IF EXISTS (SELECT 1 FROM public.capability_policies WHERE id=new_policy_id) THEN
    RAISE EXCEPTION 'policy:0638-id-already-exists';
  END IF;

  INSERT INTO public.capability_policies(
    id,logical_policy_id,version,supersedes_version_id,status,valid_from,
    homologated_at,homologation_origin
  )
  VALUES(
    new_policy_id,'politica-capacidades-diario',9,previous_policy.id,'homologated',
    current_date,now(),'decisao-do-proprietario'
  );

  INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
  SELECT new_policy_id,r.engagement_kind_id,r.capability_id,r.scope_dimensions
  FROM public.capability_policy_rules r
  WHERE r.policy_id=previous_policy.id
    AND r.engagement_kind_id <> 'rh-profissionais-da-rede';

  INSERT INTO public.capability_policy_rules(policy_id,engagement_kind_id,capability_id,scope_dimensions)
  VALUES
    (new_policy_id,'administrador-geral-do-sigem','gerir-importacao-de-dados',ARRAY['network']::text[]),
    (new_policy_id,'ciece-estatistica','localizar-servidor-por-identificador',ARRAY['network']::text[]),
    (new_policy_id,'ciece-estatistica','manter-lotacao-da-escola',ARRAY['network']::text[]);
END
$migration$;
