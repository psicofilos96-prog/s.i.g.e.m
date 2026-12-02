\set ON_ERROR_STOP on
BEGIN;
-- Testes da 0645: consulta em lote por posição, limites próprios do lote, entrada estrita
-- por posição, auditoria sem dados pessoais e privilégios.
-- Dependências declaradas: bootstrap da CI, teste 0637 (pessoa "Maria Exemplo" para
-- 529.982.247-25), 0642, 0644 e 0645. Tudo criado aqui é desfeito pelo ROLLBACK final.
-- Usa os mesmos stubs de identidade e de política do teste 0644.

DO $pre$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'dp_identity_lookup_events'
      AND column_name = 'lookup_kind'
  ) THEN
    RAISE EXCEPTION 'dp-batch-test:0645-not-applied';
  END IF;
  IF to_regprocedure('public.dp_lookup_persons_by_cpf_batch(text[])') IS NULL THEN
    RAISE EXCEPTION 'dp-batch-test:function-missing';
  END IF;
END
$pre$;

SET ROLE authenticated;

-- 1. Ator autorizado: uma linha por posição, na mesma ordem da entrada.
--    Posições: CPF válido conhecido, CPF com dígito alterado, CPF válido desconhecido, texto.
DO $ordem$
DECLARE
  r record;
  n integer := 0;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'a7a7a7a7-a7a7-a7a7-a7a7-a7a7a7a7a7a7', true);
  PERFORM set_config('app.principal_id', '', true);
  PERFORM set_config('app.person_id', '22222222-2222-2222-2222-222222222222', true);
  PERFORM set_config('app.network_allowed', 'true', true);
  PERFORM set_config('app.school_allowed', 'false', true);

  FOR r IN
    SELECT * FROM public.dp_lookup_persons_by_cpf_batch(
      ARRAY['529.982.247-25','98765432109','168.995.350-09','abc']
    ) ORDER BY ordinal
  LOOP
    n := n + 1;
    IF r.ordinal <> n THEN
      RAISE EXCEPTION 'dp-batch-test:ordinal-out-of-order:%', n;
    END IF;
    IF n = 1 AND r.outcome <> 'encontrado' THEN
      RAISE EXCEPTION 'dp-batch-test:known-cpf-not-found:%', r.outcome;
    END IF;
    IF n = 2 AND r.outcome <> 'entrada-invalida' THEN
      RAISE EXCEPTION 'dp-batch-test:invalid-mod11-accepted:%', r.outcome;
    END IF;
    IF n = 3 AND r.outcome <> 'nao-encontrado' THEN
      RAISE EXCEPTION 'dp-batch-test:unknown-cpf-wrong-outcome:%', r.outcome;
    END IF;
    IF n = 4 AND r.outcome <> 'entrada-invalida' THEN
      RAISE EXCEPTION 'dp-batch-test:non-numeric-accepted:%', r.outcome;
    END IF;
    IF n = 1 AND (r.person_id IS NULL OR r.display_name IS NULL) THEN
      RAISE EXCEPTION 'dp-batch-test:found-without-person';
    END IF;
    IF n <> 1 AND (r.person_id IS NOT NULL OR r.display_name IS NOT NULL) THEN
      RAISE EXCEPTION 'dp-batch-test:personal-data-on-non-match:%', n;
    END IF;
  END LOOP;

  IF n <> 4 THEN
    RAISE EXCEPTION 'dp-batch-test:row-count:%', n;
  END IF;
END
$ordem$;

RESET ROLE;

-- 2. Auditoria do lote: uma linha por posição com lookup_kind = 'lote', e nenhuma coluna
--    da tabela guarda CPF, HMAC, nome ou entrada.
DO $audit$
DECLARE
  c integer;
BEGIN
  SELECT count(*) INTO c
  FROM public.dp_identity_lookup_events
  WHERE actor_user_id = 'a7a7a7a7-a7a7-a7a7-a7a7-a7a7a7a7a7a7'
    AND lookup_kind = 'lote';
  IF c < 4 THEN
    RAISE EXCEPTION 'dp-batch-test:audit-rows-missing:%', c;
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'dp_identity_lookup_events'
      AND column_name IN ('cpf','cpf_hmac','nome','display_name','input','entrada')
  ) THEN
    RAISE EXCEPTION 'dp-batch-test:audit-stores-personal-data';
  END IF;
END
$audit$;

SET ROLE authenticated;

-- 3. Tamanho fora do intervalo: zero e 501 posições são negadas com limite-excedido,
--    em uma única linha de resposta (ordinal 0).
DO $tamanho$
DECLARE
  r record;
  c integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'a7a7a7a7-a7a7-a7a7-a7a7-a7a7a7a7a7a7', true);
  PERFORM set_config('app.network_allowed', 'true', true);

  SELECT * INTO r FROM public.dp_lookup_persons_by_cpf_batch(ARRAY[]::text[]);
  IF r.outcome <> 'negada' OR r.denial_reason <> 'limite-excedido' OR r.ordinal <> 0 THEN
    RAISE EXCEPTION 'dp-batch-test:empty-batch-not-denied';
  END IF;

  SELECT count(*) INTO c FROM public.dp_lookup_persons_by_cpf_batch(
    (SELECT array_agg('168.995.350-09'::text) FROM generate_series(1, 501))
  );
  IF c <> 1 THEN
    RAISE EXCEPTION 'dp-batch-test:oversized-batch-row-count:%', c;
  END IF;
  SELECT * INTO r FROM public.dp_lookup_persons_by_cpf_batch(
    (SELECT array_agg('168.995.350-09'::text) FROM generate_series(1, 501))
  );
  IF r.outcome <> 'negada' OR r.denial_reason <> 'limite-excedido' THEN
    RAISE EXCEPTION 'dp-batch-test:oversized-batch-not-denied';
  END IF;
END
$tamanho$;

-- 4. Ator não autorizado: uma negativa por chamada, sem busca e sem dado pessoal.
DO $negada$
DECLARE
  r record;
  c integer;
BEGIN
  PERFORM set_config('request.jwt.claim.sub', 'cccccccc-cccc-cccc-cccc-cccccccccccc', true);
  PERFORM set_config('app.principal_id', 'cccccccc-cccc-cccc-cccc-cccccccccccc', true);
  PERFORM set_config('app.network_allowed', 'false', true);
  PERFORM set_config('app.school_allowed', 'false', true);

  SELECT count(*) INTO c FROM public.dp_lookup_persons_by_cpf_batch(
    ARRAY['529.982.247-25','168.995.350-09']
  );
  IF c <> 1 THEN
    RAISE EXCEPTION 'dp-batch-test:denied-batch-row-count:%', c;
  END IF;
  SELECT * INTO r FROM public.dp_lookup_persons_by_cpf_batch(ARRAY['529.982.247-25']);
  IF r.outcome <> 'negada' OR r.denial_reason <> 'capacidade-insuficiente'
     OR r.person_id IS NOT NULL OR r.display_name IS NOT NULL THEN
    RAISE EXCEPTION 'dp-batch-test:denied-batch-leaks';
  END IF;
END
$negada$;

-- 5. Sessão ausente: exceção, sem evento.
DO $sessao$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', '', true);
  BEGIN
    PERFORM public.dp_lookup_persons_by_cpf_batch(ARRAY['529.982.247-25']);
    RAISE EXCEPTION 'dp-batch-test:session-not-required';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM <> 'session:required' THEN
      RAISE;
    END IF;
  END;
END
$sessao$;

-- 6. Privilégios: somente authenticated executa.
DO $grants$
BEGIN
  IF has_function_privilege('anon', 'public.dp_lookup_persons_by_cpf_batch(text[])', 'EXECUTE') THEN
    RAISE EXCEPTION 'dp-batch-test:anon-can-execute';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.dp_lookup_persons_by_cpf_batch(text[])', 'EXECUTE') THEN
    RAISE EXCEPTION 'dp-batch-test:authenticated-cannot-execute';
  END IF;
END
$grants$;

ROLLBACK;
