\set ON_ERROR_STOP on
BEGIN;
-- Testes da 0642 (comportamento integrado: negativas levantam exceção).
-- Dependências declaradas: bootstrap da CI e o teste 0637, que confirma a pessoa
-- "Maria Exemplo" (529.982.247-25) e o identificador cpf-hmac correspondente.
-- O bootstrap usa stubs de CPF e de política; a validação de produção é outra etapa.
-- Cada bloco define explicitamente todo o contexto de sessão que usa (sem herança entre blocos).
-- Tudo criado aqui é desfeito pelo ROLLBACK final.

DO $pre$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.institutional_persons
    WHERE display_name = 'Maria Exemplo' AND actor_nature = 'pessoa-natural'
  ) THEN
    RAISE EXCEPTION 'dp-lookup-test:prerequisite-0637-person-missing';
  END IF;
END
$pre$;

SELECT set_config('app.expected_person_id', (
  SELECT i.person_id::text FROM public.institutional_person_identifiers i
  WHERE i.identifier_kind = 'cpf-hmac' AND i.value = public.technical_cpf_hmac('52998224725')
), true);

-- Principais setoriais adicionais (somente nesta transação).
INSERT INTO public.institutional_sector_principals(
  id, auth_user_id, station_code, scope_kind, school_id, provenance, provisioning_operation
) VALUES
  ('10101010-1010-1010-1010-101010101010','10101010-1010-1010-1010-101010101010','direcao_escolar','school','school-1','test-0642','test-0642-direcao'),
  ('20202020-2020-2020-2020-202020202020','20202020-2020-2020-2020-202020202020','orientacao_pedagogica','network',NULL,'test-0642','test-0642-orientacao'),
  ('30303030-3030-3030-3030-303030303030','30303030-3030-3030-3030-303030303030','supervisao','network',NULL,'test-0642','test-0642-supervisao'),
  ('40404040-4040-4040-4040-404040404040','40404040-4040-4040-4040-404040404040','administracao_geral','school','school-1','test-0642','test-0642-ag-escola');

SET ROLE authenticated;

-- 1. Negativas de autorização: CIECE, Secretaria Escolar, Direção, Orientação, supervisão
--    (outra estação, escopo de rede) e principal da AG com escopo de escola.
DO $neg$
DECLARE
  failure text;
  v text;
  principals text[] := ARRAY[
    'cccccccc-cccc-cccc-cccc-cccccccccccc',
    'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',
    '10101010-1010-1010-1010-101010101010',
    '20202020-2020-2020-2020-202020202020',
    '30303030-3030-3030-3030-303030303030',
    '40404040-4040-4040-4040-404040404040'
  ];
BEGIN
  FOREACH v IN ARRAY principals LOOP
    PERFORM set_config('request.jwt.claim.sub', v, true);
    PERFORM set_config('app.principal_id', v, true);
    PERFORM set_config('app.person_id', '', true);
    PERFORM set_config('app.network_allowed', 'false', true);
    PERFORM set_config('app.school_allowed', 'false', true);
    BEGIN
      PERFORM * FROM public.dp_lookup_person_by_cpf('52998224725');
      RAISE EXCEPTION 'dp-lookup-test:unauthorized-accepted:%', v;
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS failure = MESSAGE_TEXT;
      IF failure NOT LIKE '%dp-lookup:capability-required%' THEN RAISE; END IF;
    END;
  END LOOP;
END
$neg$;

-- 2. Autorização positiva: principal da Administração Geral em escopo de rede.
DO $pos$
DECLARE
  r record;
  expected_person uuid := nullif(current_setting('app.expected_person_id', true), '')::uuid;
BEGIN
  IF expected_person IS NULL THEN RAISE EXCEPTION 'dp-lookup-test:fixture-person-missing'; END IF;
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('529.982.247-25');
  IF r.outcome <> 'encontrado' OR r.person_id IS DISTINCT FROM expected_person
     OR r.display_name <> 'Maria Exemplo' THEN
    RAISE EXCEPTION 'dp-lookup-test:sector-admin-match-failed';
  END IF;
END
$pos$;

-- 3. Autorização humana: administrador geral por engagement de rede.
DO $human$
DECLARE
  r record;
  expected_person uuid := nullif(current_setting('app.expected_person_id', true), '')::uuid;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
  PERFORM set_config('app.principal_id', '', true);
  PERFORM set_config('app.person_id', '22222222-2222-2222-2222-222222222222', true);
  PERFORM set_config('app.network_allowed', 'true', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
  IF r.outcome <> 'encontrado' OR r.person_id IS DISTINCT FROM expected_person THEN
    RAISE EXCEPTION 'dp-lookup-test:human-admin-match-failed';
  END IF;
END
$human$;

-- 4. Entrada inválida (autorizado): CPF com dígitos errados, texto sem dígitos, tamanho acima
--    de 32 caracteres, vazio e nulo. Caracteres não numéricos misturados a dígitos válidos
--    são tratados pelo teste 0644, que torna a entrada estrita.
DO $input$
DECLARE
  r record;
  c text;
  inputs text[] := ARRAY[
    '111.111.111-11',
    'abcdefghijk',
    '5299822472',
    repeat('5', 33),
    repeat('529.982.247-25 ', 3),
    '',
    '   '
  ];
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  FOREACH c IN ARRAY inputs LOOP
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf(c);
    IF r.outcome <> 'entrada-invalida' OR r.person_id IS NOT NULL OR r.display_name IS NOT NULL THEN
      RAISE EXCEPTION 'dp-lookup-test:invalid-input-accepted:%', length(c);
    END IF;
  END LOOP;
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf(NULL::text);
  IF r.outcome <> 'entrada-invalida' THEN
    RAISE EXCEPTION 'dp-lookup-test:null-input-accepted';
  END IF;
END
$input$;

-- 5. Não encontrado: CPF válido sem identidade cadastrada.
DO $nf$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('16899535009');
  IF r.outcome <> 'nao-encontrado' OR r.person_id IS NOT NULL THEN
    RAISE EXCEPTION 'dp-lookup-test:missing-identity-result-invalid';
  END IF;
END
$nf$;

-- 6. Conflito: identidade ligada a uma entidade (não pessoa natural) não revela nome.
--    A restrição UNIQUE(identifier_kind, value) impede duas pessoas com o mesmo HMAC; por isso o
--    caminho testado é o de natureza não natural. Dentro de savepoint, desfeito logo depois.
RESET ROLE;
SAVEPOINT dp_conflito;
INSERT INTO public.institutional_persons(id, display_name, actor_nature)
VALUES ('91919191-9191-9191-9191-919191919191', 'Entidade Teste', 'entidade');
INSERT INTO public.institutional_person_identifiers(person_id, identifier_kind, value)
VALUES ('91919191-9191-9191-9191-919191919191', 'cpf-hmac', public.technical_cpf_hmac('16899535009'));
SET ROLE authenticated;

DO $conf$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('16899535009');
  IF r.outcome <> 'conflito' OR r.person_id IS NOT NULL OR r.display_name IS NOT NULL THEN
    RAISE EXCEPTION 'dp-lookup-test:conflict-not-reported';
  END IF;
END
$conf$;

RESET ROLE;
ROLLBACK TO SAVEPOINT dp_conflito;
SET ROLE authenticated;

-- Depois do rollback do savepoint, o mesmo CPF volta a ser não encontrado (sem vazamento de estado).
DO $conf_after$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('16899535009');
  IF r.outcome <> 'nao-encontrado' THEN
    RAISE EXCEPTION 'dp-lookup-test:savepoint-state-leaked';
  END IF;
END
$conf_after$;

-- 7. Sessão ausente: exceção específica, mesmo com principal autorizado configurado.
DO $sess$
DECLARE failure text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  BEGIN
    PERFORM * FROM public.dp_lookup_person_by_cpf('52998224725');
    RAISE EXCEPTION 'dp-lookup-test:session-required-not-enforced';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure = MESSAGE_TEXT;
    IF failure NOT LIKE '%session:required%' THEN RAISE; END IF;
  END;
END
$sess$;

-- 8. Limite de 20 consultas em 10 minutos, em usuário isolado (sem estado herdado de outros blocos).
DO $rate$
DECLARE
  r record;
  failure text;
  i integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'a7a7a7a7-a7a7-a7a7-a7a7-a7a7a7a7a7a7', true);
  PERFORM set_config('app.principal_id', '', true);
  PERFORM set_config('app.person_id', '22222222-2222-2222-2222-222222222222', true);
  PERFORM set_config('app.network_allowed', 'true', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  FOR i IN 1..20 LOOP
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf('98765432109');
    IF r.outcome <> 'entrada-invalida' THEN
      RAISE EXCEPTION 'dp-lookup-test:invalid-attempt-not-counted:%', i;
    END IF;
  END LOOP;
  BEGIN
    PERFORM * FROM public.dp_lookup_person_by_cpf('98765432109');
    RAISE EXCEPTION 'dp-lookup-test:rate-limit-not-enforced';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure = MESSAGE_TEXT;
    IF failure NOT LIKE '%dp-lookup:rate-limited%' THEN RAISE; END IF;
  END;
END
$rate$;

-- O limite de um usuário não afeta outro.
DO $rate_iso$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
  IF r.outcome <> 'encontrado' THEN
    RAISE EXCEPTION 'dp-lookup-test:rate-limit-leaked-to-other-user';
  END IF;
END
$rate_iso$;

-- 9. Privilégios da função.
DO $grants$
BEGIN
  IF NOT pg_catalog.has_function_privilege('authenticated', 'public.dp_lookup_person_by_cpf(text)', 'EXECUTE')
     OR pg_catalog.has_function_privilege('anon', 'public.dp_lookup_person_by_cpf(text)', 'EXECUTE')
     OR pg_catalog.has_function_privilege('service_role', 'public.dp_lookup_person_by_cpf(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'dp-lookup-test:function-grants-not-restricted';
  END IF;
END
$grants$;

RESET ROLE;

-- 10. Auditoria e imutabilidade. A mensagem de imutabilidade varia entre ambientes (o bootstrap
--     da CI e a produção usam textos diferentes); por isso o teste confere SQLSTATE, mensagem
--     aceita e que o conteúdo da tabela não muda após a tentativa rejeitada.
DO $audit$
DECLARE
  msg text;
  st text;
  before_md text;
  after_md text;
  terms text[] := ARRAY[
    '52998224725', '529.982.247-25', '16899535009', '98765432109',
    'Maria Exemplo', 'Entidade Teste',
    public.technical_cpf_hmac('52998224725'),
    public.technical_cpf_hmac('16899535009'),
    public.technical_cpf_hmac('98765432109')
  ];
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events e
    WHERE e.actor_user_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd'::uuid
      AND e.actor_principal_id = 'dddddddd-dddd-dddd-dddd-dddddddddddd'::uuid
      AND e.actor_engagement_id IS NULL AND e.outcome = 'encontrado'
  ) THEN RAISE EXCEPTION 'dp-lookup-test:sector-principal-audit-missing'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events e
    WHERE e.actor_user_id = '11111111-1111-1111-1111-111111111111'::uuid
      AND e.actor_engagement_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'::uuid
      AND e.actor_principal_id IS NULL AND e.outcome = 'encontrado'
  ) THEN RAISE EXCEPTION 'dp-lookup-test:human-engagement-audit-missing'; END IF;

  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'dp_identity_lookup_events'
      AND column_name ~* '(cpf|hmac|name|nome|value|valor|search|pesquis)'
  ) THEN RAISE EXCEPTION 'dp-lookup-test:sensitive-audit-column'; END IF;

  IF (SELECT count(*) FROM public.dp_identity_lookup_events WHERE outcome = 'encontrado') < 2
     OR NOT EXISTS (SELECT 1 FROM public.dp_identity_lookup_events WHERE outcome = 'entrada-invalida')
     OR NOT EXISTS (SELECT 1 FROM public.dp_identity_lookup_events WHERE outcome = 'nao-encontrado') THEN
    RAISE EXCEPTION 'dp-lookup-test:audit-outcomes-incomplete';
  END IF;

  -- Nenhum evento contém CPF, HMAC ou nome. Os termos numéricos são de 11 dígitos sem
  -- sequências que possam ocorrer em UUIDs (ex.: 11111111111 ocorre dentro de 111111111111).
  IF (SELECT count(*)
      FROM public.dp_identity_lookup_events e, unnest(terms) AS t(term)
      WHERE e::text LIKE '%' || t.term || '%') <> 0 THEN
    RAISE EXCEPTION 'dp-lookup-test:audit-contains-sensitive-term';
  END IF;

  SELECT md5(coalesce(string_agg(e::text, '|' ORDER BY e.id), '')) INTO before_md
  FROM public.dp_identity_lookup_events e;

  BEGIN
    UPDATE public.dp_identity_lookup_events SET outcome = 'conflito';
    RAISE EXCEPTION 'dp-lookup-test:audit-update-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT, st = RETURNED_SQLSTATE;
    IF msg = 'dp-lookup-test:audit-update-accepted' OR st <> 'P0001'
       OR (msg NOT LIKE '%imutável%' AND msg NOT LIKE '%append-only%') THEN
      RAISE;
    END IF;
  END;

  BEGIN
    DELETE FROM public.dp_identity_lookup_events;
    RAISE EXCEPTION 'dp-lookup-test:audit-delete-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT, st = RETURNED_SQLSTATE;
    IF msg = 'dp-lookup-test:audit-delete-accepted' OR st <> 'P0001'
       OR (msg NOT LIKE '%imutável%' AND msg NOT LIKE '%append-only%') THEN
      RAISE;
    END IF;
  END;

  SELECT md5(coalesce(string_agg(e::text, '|' ORDER BY e.id), '')) INTO after_md
  FROM public.dp_identity_lookup_events e;
  IF before_md IS DISTINCT FROM after_md THEN
    RAISE EXCEPTION 'dp-lookup-test:audit-state-changed-after-rejected-mutation';
  END IF;

  IF pg_catalog.has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'SELECT')
     OR pg_catalog.has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'INSERT')
     OR pg_catalog.has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'UPDATE')
     OR pg_catalog.has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'DELETE') THEN
    RAISE EXCEPTION 'dp-lookup-test:audit-direct-access-granted';
  END IF;

  IF EXISTS (SELECT 1 FROM public.institutional_person_identifiers WHERE value = '52998224725') THEN
    RAISE EXCEPTION 'dp-lookup-test:cpf-plaintext-persisted';
  END IF;
END
$audit$;

ROLLBACK;
