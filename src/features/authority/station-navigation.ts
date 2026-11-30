/**
 * BQ.1 Lote 2 — isolamento de navegação por estação setorial (conta de setor ≠ pessoa).
 * Só organiza a TELA: o banco (effective_capabilities + RLS + writers) continua a única garantia.
 * Contas humanas não passam por aqui (caminho humano inalterado).
 */
export type SectorStation =
  | "ciece"
  | "supervisao"
  | "alimentacao"
  | "avaliacao"
  | "secretaria_escolar"
  | "direcao_escolar"
  | "orientacao_pedagogica"
  | "inclusao_nei";

export type SectorPrincipal = {
  id: string;
  station: SectorStation;
  scope: "network" | "school";
  schoolId: string | null;
};

/** Rotas comuns de leitura pessoal/ajuda, sem dado institucional de outra estação. */
const COMMON = ["/", "/ajuda", "/avisos", "/tarefas", "/calendario-escolar", "/acervo-documental"] as const;

export const STATION_LABEL: Record<SectorStation, string> = {
  ciece: "CIECE — Informação e Estatística",
  supervisao: "Supervisão Escolar",
  alimentacao: "Alimentação Escolar",
  avaliacao: "Avaliação Educacional",
  secretaria_escolar: "Secretaria Escolar",
  direcao_escolar: "Direção Escolar",
  orientacao_pedagogica: "Orientação Pedagógica",
  inclusao_nei: "Inclusão — NEI (central)",
};

export const STATION_HOME: Record<SectorStation, string> = {
  ciece: "/ciece",
  supervisao: "/supervisao-escolar",
  alimentacao: "/alimentacao-escolar",
  avaliacao: "/avaliacao-desempenho",
  secretaria_escolar: "/secretaria",
  direcao_escolar: "/direcao",
  orientacao_pedagogica: "/orientacao",
  inclusao_nei: "/inclusao",
};

export const STATION_ROUTES: Record<SectorStation, readonly string[]> = {
  ciece: ["/ciece", "/secretaria/tabelas-semed", "/mapa-censo-2026", "/mapa-mensal-2026", "/consolidado-2026", "/mapa-estatistico", "/mapa-estatistico-rede", "/qualidade-dos-dados", "/revisao-de-anomalias", "/paineis", "/relatorios", "/relatorios/personalizado", "/numeros", "/integracoes", "/central-de-integracoes", "/importacoes", "/unidades", "/base-de-conhecimento", "/censo-escolar", "/educacenso", "/alunos", "/turmas", "/docserv", "/profissionais"],
  supervisao: ["/supervisao-escolar", "/acompanhamento-unidades", "/relatorios", "/relatorios/personalizado", "/numeros", "/unidades", "/mapa-censo-2026", "/mapa-mensal-2026", "/consolidado-2026", "/parametros"],
  alimentacao: ["/alimentacao-escolar", "/unidades", "/relatorios", "/relatorios/personalizado", "/numeros"],
  avaliacao: ["/avaliacao-desempenho", "/acompanhamento-avaliacao", "/paineis", "/relatorios", "/relatorios/personalizado", "/numeros", "/alunos", "/turmas"],
  secretaria_escolar: ["/secretaria", "/matriculas", "/transferencias", "/carteirinhas", "/autorizacoes-familia", "/transporte-escolar", "/comunicacao-escolar", "/profissionais", "/quadro-docente", "/gestao-escolar", "/relatorios", "/relatorios/personalizado", "/numeros", "/alunos", "/ficha-longitudinal", "/turmas", "/enturmacoes", "/mapa-censo-2026", "/mapa-mensal-2026", "/mapa-estatistico", "/documentos-escolares", "/horarios", "/educacenso", "/docserv", "/visitas-escolares", "/calendario-escolar", "/acervo-documental", "/tarefas", "/avisos", "/ajuda"],
  direcao_escolar: ["/direcao", "/matriculas", "/transferencias", "/carteirinhas", "/autorizacoes-familia", "/transporte-escolar", "/comunicacao-escolar", "/quadro-docente", "/relatorios", "/relatorios/personalizado", "/numeros", "/secretaria/tabelas-semed", "/secretaria/modelos-de-texto", "/gestao-escolar", "/alunos", "/turmas", "/profissionais", "/mapa-censo-2026", "/mapa-mensal-2026", "/mapa-estatistico", "/horarios", "/paineis", "/alimentacao-escolar", "/educacenso", "/docserv", "/visitas-escolares"],
  orientacao_pedagogica: ["/orientacao", "/matriculas", "/quadro-docente", "/relatorios", "/relatorios/personalizado", "/numeros", "/secretaria/modelos-de-texto", "/planejamento", "/alunos", "/turmas", "/horarios"],
  inclusao_nei: ["/inclusao", "/unidades", "/relatorios", "/relatorios/personalizado", "/numeros", "/alunos"],
};

const matches = (path: string, route: string) =>
  route === "/" ? path === "/" : path === route || path.startsWith(`${route}/`);

/** Rota permitida à estação; desconhecida ⇒ recusa (fail closed). */
export function stationAllowsPath(station: string, path: string): boolean {
  if (!Object.hasOwn(STATION_ROUTES, station)) return false;
  const routes = (STATION_ROUTES as Record<string, readonly string[] | undefined>)[station];
  if (!routes) return false;
  return [...COMMON, ...routes].some((r) => matches(path, r));
}
