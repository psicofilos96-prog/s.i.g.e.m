-- 0648 — Migration sem efeito de dados. Existe para que o runner de migrations da plataforma
-- aplique em lote as pendências anteriores (0642 a 0647), na ordem do journal.
-- Não altera tabelas, funções, dados nem permissões.

SELECT 1;
