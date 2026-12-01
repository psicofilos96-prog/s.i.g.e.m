\set ON_ERROR_STOP on
BEGIN;
-- Testes da 0644: negativas auditadas, resposta neutra à existência do CPF, entrada estrita,
-- limite de consultas, teto de auditoria e imutabilidade do registro.
-- Dependências declaradas: bootstrap da CI, teste 0637 (pessoa "Maria Exemplo" para
-- 529.982.247-25), 0642 e 0644. Tudo criado aqui é desfeito pelo ROLLBACK final.
-- O bootstrap da CI usa stubs de CPF e de política; a validação de produção é outra etapa.

DO $pre$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'dp_identity_lookup_events'
      AND column_name = 'denial_reason'
  ) THEN
    RAISE EXCEPTION 'dp-denial-test:0644-not-applied';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.institutional_persons
    WHERE display_name = 'Maria Exemplo' AND actor_nature = 'pessoa-natural'
  ) THEN
    RAISE EXCEPTION 'dp-denial-test:prerequisite-0637-person-missing';
  END IF;
END
$pre$;

-- Principais setoriais adicionais, criados apenas nesta transação.
INSERT INTO public.institutional_sector_principals(
  id, auth_user_id, station_code, scope_kind, school_id, provenance, provisioning_operation
) VALUES
  ('10101010-1010-1010-1010-101010101010','10101010-1010-1010-1010-101010101010','direcao_escolar','school','school-1','test-0644','test-0644-direcao'),
  ('20202020-2020-2020-2020-202020202020','20202020-2020-2020-2020-202020202020','orientacao_pedagogica','network',NULL,'test-0644','test-0644-orientacao'),
  ('30303030-3030-3030-3030-303030303030','30303030-3030-3030-3030-303030303030','supervisao','network',NULL,'test-0644','test-0644-supervisao'),
  ('40404040-4040-4040-4040-404040404040','40404040-4040-4040-4040-404040404040','administracao_geral','school','school-1','test-0644','test-0644-ag-escola');

SET ROLE authenticated;

-- 1. Negativas: perfis sem a capacidade, inclusive principal de outra estação, principal da AG
--    com escopo de escola e ator sem principal. Todas retornam negada e nenhum dado pessoal.
DO $neg$
DECLARE
  r record;
  cases text[][] := ARRAY[
    ARRAY['cccccccc-cccc-cccc-cccc-cccccccccccc','cccccccc-cccc-cccc-cccc-cccccccccccc'],
    ARRAY['eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'],
    ARRAY['10101010-1010-1010-1010-101010101010','10101010-1010-1010-1010-101010101010'],
    ARRAY['20202020-2020-2020-2020-202020202020','20202020-2020-2020-2020-202020202020'],
    ARRAY['30303030-3030-3030-3030-303030303030','30303030-3030-3030-3030-303030303030'],
    ARRAY['40404040-4040-4040-4040-404040404040','40404040-4040-4040-4040-404040404040'],
    ARRAY['b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1','']
  ];
  i integer;
BEGIN
  FOR i IN 1..array_length(cases, 1) LOOP
    PERFORM set_config('request.jwt.claim.sub', cases[i][1], true);
    PERFORM set_config('app.principal_id', cases[i][2], true);
    PERFORM set_config('app.person_id', '', true);
    PERFORM set_config('app.network_allowed', 'false', true);
    PERFORM set_config('app.school_allowed', 'false', true);
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
    IF r.outcome IS DISTINCT FROM 'negada'
       OR r.denial_reason IS DISTINCT FROM 'capacidade-insuficiente'
       OR r.person_id IS NOT NULL OR r.display_name IS NOT NULL THEN
      RAISE EXCEPTION 'dp-denial-test:unauthorized-not-denied:%', cases[i][1];
    END IF;
  END LOOP;
END
$neg$;

-- 2. Neutralidade: para o mesmo ator negado, CPF válido conhecido, CPF válido desconhecido,
--    CPF inválido, texto e nulo produzem exatamente a mesma resposta.
DO $neutral$
DECLARE
  r record;
  v_first record;
  inputs text[] := ARRAY['52998224725','16899535009','11111111111','abc',NULL];
  i integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-cccccccccccc', true);
  PERFORM set_config('app.principal_id', 'cccccccc-cccc-cccc-cccc-cccccccccccc', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  FOR i IN 1..array_length(inputs, 1) LOOP
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf(inputs[i]);
    IF i = 1 THEN
      v_first := r;
    ELSIF r.outcome IS DISTINCT FROM v_first.outcome
       OR r.denial_reason IS DISTINCT FROM v_first.denial_reason
       OR r.person_id IS NOT NULL THEN
      RAISE EXCEPTION 'dp-denial-test:denial-depends-on-input:%', i;
    END IF;
  END LOOP;
END
$neutral$;

-- 3. Sessão ausente: exceção, sem ator. A tabela exige actor_user_id NOT NULL, então não há evento.
DO $sess$
DECLARE failure text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  BEGIN
    PERFORM * FROM public.dp_lookup_person_by_cpf('52998224725');
    RAISE EXCEPTION 'dp-denial-test:session-required-not-enforced';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS failure = MESSAGE_TEXT;
    IF failure NOT LIKE '%session:required%' THEN RAISE; END IF;
  END;
END
$sess$;

-- 4. Entrada estrita para ator autorizado (principal da AG).
DO $input$
DECLARE
  r record;
  c text;
  invalid_inputs text[] := ARRAY[
    '111.111.111-11',
    'abcdefghijk',
    '529982247A5',
    '529.982.247-25x',
    '5299822472',
    '',
    '   ',
    repeat('5', 33),
    repeat('529.982.247-25 ', 3)
  ];
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  FOREACH c IN ARRAY invalid_inputs LOOP
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf(c);
    IF r.outcome IS DISTINCT FROM 'entrada-invalida' OR r.person_id IS NOT NULL THEN
      RAISE EXCEPTION 'dp-denial-test:invalid-input-accepted:%', length(c);
    END IF;
  END LOOP;
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf(NULL::text);
  IF r.outcome IS DISTINCT FROM 'entrada-invalida' THEN
    RAISE EXCEPTION 'dp-denial-test:null-input-accepted';
  END IF;
  -- Formato com pontos e hífen é aceito; o resultado depende apenas dos dígitos.
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('529.982.247-25');
  IF r.outcome <> 'encontrado' OR r.display_name <> 'Maria Exemplo' THEN
    RAISE EXCEPTION 'dp-denial-test:formatted-cpf-not-found';
  END IF;
END
$input$;

-- 5. Conflito: uma identidade ligada a pessoa que não é pessoa natural não revela nome.
--    A restrição UNIQUE(identifier_kind, value) impede duas pessoas com o mesmo HMAC; por isso
--    o caminho testado é o de natureza não natural. Dentro de savepoint, desfeito logo após.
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
    RAISE EXCEPTION 'dp-denial-test:conflict-not-reported';
  END IF;
END
$conf$;

RESET ROLE;
ROLLBACK TO SAVEPOINT dp_conflito;
SET ROLE authenticated;

-- Após o rollback do savepoint, o mesmo CPF volta a ser não encontrado (isolamento).
DO $conf_after$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('16899535009');
  IF r.outcome <> 'nao-encontrado' THEN
    RAISE EXCEPTION 'dp-denial-test:savepoint-state-leaked';
  END IF;
END
$conf_after$;

-- 6. Limite de consultas concedidas: 20 por usuário em 10 minutos. A 21ª vira negada
--    com limite-excedido e continua negada nas chamadas seguintes. Usuário isolado.
DO $rate$
DECLARE
  r record;
  i integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'a7a7a7a7-a7a7-a7a7-a7a7-a7a7a7a7a7a7', true);
  PERFORM set_config('app.principal_id', '', true);
  PERFORM set_config('app.person_id', '22222222-2222-2222-2222-222222222222', true);
  PERFORM set_config('app.network_allowed', 'true', true);
  PERFORM set_config('app.school_allowed', 'false', true);
  FOR i IN 1..20 LOOP
    SELECT * INTO r FROM public.dp_lookup_person_by_cpf('11111111111');
    IF r.outcome <> 'entrada-invalida' THEN
      RAISE EXCEPTION 'dp-denial-test:granted-attempt-not-counted:%', i;
    END IF;
  END LOOP;
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('11111111111');
  IF r.outcome <> 'negada' OR r.denial_reason <> 'limite-excedido' OR r.person_id IS NOT NULL THEN
    RAISE EXCEPTION 'dp-denial-test:rate-limit-not-reported';
  END IF;
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
  IF r.outcome <> 'negada' OR r.denial_reason <> 'limite-excedido' THEN
    RAISE EXCEPTION 'dp-denial-test:rate-limit-not-sticky';
  END IF;
END
$rate$;

-- O limite de um usuário não afeta outro: o principal da AG continua consultando.
DO $rate_isolation$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.principal_id', 'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
  IF r.outcome <> 'encontrado' THEN
    RAISE EXCEPTION 'dp-denial-test:rate-limit-leaked-to-other-user';
  END IF;
END
$rate_isolation$;

-- 7. Teto de auditoria: com 50 negativas já registradas na janela, a negativa continua
--    sendo devolvida, mas nenhum novo evento é gravado.
RESET ROLE;
INSERT INTO public.dp_identity_lookup_events(actor_user_id, actor_engagement_id, actor_principal_id, outcome, denial_reason)
SELECT 'b8b8b8b8-b8b8-b8b8-b8b8-b8b8b8b8b8b8', NULL, NULL, 'negada', 'capacidade-insuficiente'
FROM generate_series(1, 50);
SET ROLE authenticated;

DO $cap$
DECLARE r record;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'b8b8b8b8-b8b8-b8b8-b8b8-b8b8b8b8b8b8', true);
  PERFORM set_config('app.principal_id', '', true);
  PERFORM set_config('app.person_id', '', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  SELECT * INTO r FROM public.dp_lookup_person_by_cpf('52998224725');
  IF r.outcome <> 'negada' OR r.denial_reason <> 'capacidade-insuficiente' THEN
    RAISE EXCEPTION 'dp-denial-test:cap-response-changed';
  END IF;
END
$cap$;

RESET ROLE;
DO $cap_check$
BEGIN
  IF (SELECT count(*) FROM public.dp_identity_lookup_events
      WHERE actor_user_id = 'b8b8b8b8-b8b8-b8b8-b8b8-b8b8b8b8b8b8') <> 50 THEN
    RAISE EXCEPTION 'dp-denial-test:denial-cap-not-enforced';
  END IF;
END
$cap_check$;

-- 8. Auditoria: categorias, identificação do ator, ausência de dados pessoais,
--    restrições de integridade e imutabilidade.
DO $audit$
DECLARE
  msg text;
  st text;
  before_md text;
  after_md text;
  terms text[] := ARRAY[
    '52998224725', '529.982.247-25', '16899535009', '11111111111',
    'Maria Exemplo', 'Entidade Teste',
    public.technical_cpf_hmac('52998224725'),
    public.technical_cpf_hmac('16899535009'),
    public.technical_cpf_hmac('11111111111')
  ];
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events
    WHERE outcome = 'negada' AND denial_reason = 'capacidade-insuficiente'
      AND actor_user_id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
      AND actor_principal_id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'
      AND actor_engagement_id IS NULL
  ) THEN
    RAISE EXCEPTION 'dp-denial-test:denial-audit-missing-principal';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events
    WHERE outcome = 'negada' AND denial_reason = 'capacidade-insuficiente'
      AND actor_user_id = 'b1b1b1b1-b1b1-b1b1-b1b1-b1b1b1b1b1b1'
      AND actor_principal_id IS NULL AND actor_engagement_id IS NULL
  ) THEN
    RAISE EXCEPTION 'dp-denial-test:denial-audit-missing-actor-without-principal';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.dp_identity_lookup_events
    WHERE outcome = 'negada' AND denial_reason = 'limite-excedido'
      AND actor_user_id = 'a7a7a7a7-a7a7-a7a7-a7a7-a7a7a7a7a7a7'
      AND actor_engagement_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
  ) THEN
    RAISE EXCEPTION 'dp-denial-test:rate-limit-audit-missing';
  END IF;

  IF (SELECT count(*)
      FROM public.dp_identity_lookup_events e, unnest(terms) AS t(term)
      WHERE e::text LIKE '%' || t.term || '%') <> 0 THEN
    RAISE EXCEPTION 'dp-denial-test:audit-contains-sensitive-term';
  END IF;

  -- Restrições: negada exige motivo; concedida não aceita motivo; ator não pode ter dois vínculos.
  BEGIN
    INSERT INTO public.dp_identity_lookup_events(actor_user_id, actor_principal_id, outcome, denial_reason)
    VALUES ('c0c0c0c0-c0c0-c0c0-c0c0-c0c0c0c0c0c0', NULL, 'negada', NULL);
    RAISE EXCEPTION 'dp-denial-test:negada-without-reason-accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
  BEGIN
    INSERT INTO public.dp_identity_lookup_events(actor_user_id, actor_principal_id, outcome, denial_reason)
    VALUES ('c0c0c0c0-c0c0-c0c0-c0c0-c0c0c0c0c0c0', 'dddddddd-dddd-dddd-dddd-dddddddddddd', 'encontrado', 'capacidade-insuficiente');
    RAISE EXCEPTION 'dp-denial-test:granted-with-denial-reason-accepted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;

  -- Imutabilidade: a mensagem pode variar entre ambientes; o SQLSTATE e o estado não variam.
  SELECT md5(coalesce(string_agg(e::text, '|' ORDER BY e.id), '')) INTO before_md
  FROM public.dp_identity_lookup_events e;
  BEGIN
    UPDATE public.dp_identity_lookup_events SET denial_reason = denial_reason;
    RAISE EXCEPTION 'dp-denial-test:audit-update-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT, st = RETURNED_SQLSTATE;
    IF msg = 'dp-denial-test:audit-update-accepted' OR st <> 'P0001'
       OR (msg NOT LIKE '%imutável%' AND msg NOT LIKE '%append-only%') THEN
      RAISE;
    END IF;
  END;
  BEGIN
    DELETE FROM public.dp_identity_lookup_events;
    RAISE EXCEPTION 'dp-denial-test:audit-delete-accepted';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg = MESSAGE_TEXT, st = RETURNED_SQLSTATE;
    IF msg = 'dp-denial-test:audit-delete-accepted' OR st <> 'P0001'
       OR (msg NOT LIKE '%imutável%' AND msg NOT LIKE '%append-only%') THEN
      RAISE;
    END IF;
  END;
  SELECT md5(coalesce(string_agg(e::text, '|' ORDER BY e.id), '')) INTO after_md
  FROM public.dp_identity_lookup_events e;
  IF before_md IS DISTINCT FROM after_md THEN
    RAISE EXCEPTION 'dp-denial-test:audit-state-changed-after-rejected-mutation';
  END IF;

  -- Acesso direto negado para authenticated.
  IF has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'SELECT')
     OR has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'INSERT')
     OR has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'UPDATE')
     OR has_table_privilege('authenticated', 'public.dp_identity_lookup_events', 'DELETE') THEN
    RAISE EXCEPTION 'dp-denial-test:audit-direct-access-granted';
  END IF;
END
$audit$;

-- 9. Privilégios da função.
DO $grants$
BEGIN
  IF NOT has_function_privilege('authenticated', 'public.dp_lookup_person_by_cpf(text)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.dp_lookup_person_by_cpf(text)', 'EXECUTE')
     OR has_function_privilege('service_role', 'public.dp_lookup_person_by_cpf(text)', 'EXECUTE') THEN
    RAISE EXCEPTION 'dp-denial-test:function-grants-not-restricted';
  END IF;
END
$grants$;

RESET ROLE;
ROLLBACK;
