-- 0646 — Aposenta a limpeza técnica da escola inep-99999901 (0633/0634).
-- Decisão do proprietário: a escola deixa de ser de teste e passa a ser escola real da rede.
-- Forward-fix: remove apenas a função de limpeza. Não apaga escola, identificadores,
-- proveniência nem o registro de operações. Os guardas imutáveis de 0634 continuam.
-- Não altera o rótulo originating_act_ref: essa troca é escrita de dado e fica para autorização própria.

DO $preflight$
BEGIN
  IF to_regprocedure('public.technical_cleanup_test_school_99999901(text,jsonb)') IS NULL THEN
    RAISE NOTICE 'cleanup-retire:function-already-absent';
  END IF;
END
$preflight$;

DROP FUNCTION IF EXISTS public.technical_cleanup_test_school_99999901(text, jsonb);
