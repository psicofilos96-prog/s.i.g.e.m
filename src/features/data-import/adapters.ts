/**
 * Adaptadores. Só existe parser onde há leiaute real no repositório.
 * - censo-matriz-escolas: formato curado de docs/data/escolas-itaperuna-censo2026.json (fonte, sha256, escolas[]).
 * - educacenso: leiaute oficial não está no repositório ⇒ interface declarada, parser recusa, nenhuma coluna inventada.
 * - gpe: EXTERNAL_INTEGRATION_UNDEFINED — integração histórica sem contrato nem arquivo prometido; mantida só por compatibilidade.
 */
import { normText, type ImportAdapter, type ParsedRow } from "./import-engine";
import { analyzeDpStaffWorkbook, applyDpStaffWorkbookFile, parseDpStaffWorkbookAsync, dpStaffRowsToParsed } from "./dp-staff-workbook";

const censoEscolas: ImportAdapter = {
  id: "censo-matriz-escolas",
  version: 1,
  label: "Censo — matriz de escolas (formato curado)",
  layoutStatus: "disponivel",
  layoutSource: "docs/data/escolas-itaperuna-censo2026.json",
  accepts: ".json",
  comparedFields: ["nome"],
  parse(text) {
    const j = JSON.parse(text) as { escolas?: unknown };
    if (!j || !Array.isArray(j.escolas)) throw new Error("Arquivo sem a lista \"escolas\" do formato curado.");
    return j.escolas.map((e, i): ParsedRow => {
      const o = (e ?? {}) as Record<string, unknown>;
      const ref = o["aba"] != null && o["linha"] != null ? `${String(o["aba"])}:${String(o["linha"])}` : `item:${i + 1}`;
      return { lineRef: ref, raw: o };
    });
  },
  normalize(row) {
    const inep = normText(row.raw["inep"])?.replace(/\D/g, "") ?? null;
    const nome = normText(row.raw["nome"]);
    const problems: string[] = [];
    if (!inep) problems.push("INEP ausente.");
    else if (inep.length !== 8) problems.push(`INEP com ${inep.length} dígitos; esperado 8.`);
    if (!nome) problems.push("Nome ausente.");
    return {
      identityKey: inep && inep.length === 8 ? `inep:${inep}` : null,
      values: { inep, nome, municipio: normText(row.raw["municipio"]), uf: normText(row.raw["uf"]), dependencia_na_fonte: normText(row.raw["dependenciaNaFonte"]) },
      problems,
    };
  },
  confirmFields: [{ key: "validFrom", label: "Início da vigência no SIGEM", kind: "date", required: true }],
  async apply(row, ctx, rpc) {
    const v = row.normalized ?? {};
    const { data, error } = await rpc("register_school_record_version", {
      _school: null, _base_version_id: null, _official_name: v["nome"], _address: null, _district: null,
      _location_kind: null, _active: true, _valid_from: ctx.fields["validFrom"], _justification: null,
      _act_ref: `importação ${ctx.batchId} | fonte ${ctx.sourceName} sha256:${ctx.sourceSha256} linha ${row.line_ref}${ctx.sourceRef ? ` | ${ctx.sourceRef}` : ""}`,
      _inep: v["inep"], _network_code: null,
    });
    if (error) return { ok: false, message: error.message };
    const ref = typeof data === "string" ? data : JSON.stringify(data ?? `inep:${String(v["inep"])}`);
    return { ok: true, canonicalRef: ref.slice(0, 200) };
  },
};


/**
 * Resultados de avaliação institucional/externa — leiaute PRÓPRIO do SIGEM (não é leiaute oficial de terceiros):
 * CSV com cabeçalho estudante;item;situacao;valor. Estudante = identificador SIGEM; item vazio = resultado global.
 * A avaliação (versão) e a escola são escolhidas na confirmação; o writer valida escala, item e matrícula.
 */
const SITUACOES = ["observado", "ausente", "nao-aplicado"];
const resultadoAvaliacao: ImportAdapter = {
  id: "resultado-avaliacao-institucional",
  version: 1,
  label: "Resultados de avaliação institucional (leiaute SIGEM)",
  layoutStatus: "disponivel",
  layoutSource: "src/features/data-import/adapters.ts (leiaute próprio do SIGEM)",
  accepts: ".csv",
  comparedFields: ["situacao", "valor"],
  parse(text) {
    const lines = text.replace(/^\uFEFF/, "").split(/\r?\n/).filter((l) => l.trim().length);
    if (!lines.length) throw new Error("Arquivo vazio.");
    const sep = lines[0]!.includes(";") ? ";" : ",";
    const head = lines[0]!.split(sep).map((h) => h.trim().toLowerCase());
    for (const c of ["estudante", "situacao"]) if (!head.includes(c)) throw new Error(`Coluna obrigatória ausente: ${c}.`);
    return lines.slice(1).map((l, i): ParsedRow => {
      const cells = l.split(sep); const raw: Record<string, unknown> = {};
      head.forEach((h, j) => { raw[h] = cells[j] ?? ""; });
      return { lineRef: `linha:${i + 2}`, raw };
    });
  },
  normalize(row) {
    const estudante = normText(row.raw["estudante"]); const item = normText(row.raw["item"]);
    const situacao = normText(row.raw["situacao"])?.toLowerCase() ?? null; const valor = normText(row.raw["valor"]);
    const problems: string[] = [];
    if (!estudante) problems.push("Estudante ausente.");
    if (!situacao || !SITUACOES.includes(situacao)) problems.push("Situação deve ser observado, ausente ou nao-aplicado.");
    if (situacao === "observado" && !valor) problems.push("Resultado observado sem valor.");
    if (situacao && situacao !== "observado" && valor) problems.push("Valor informado para resultado não observado.");
    return { identityKey: estudante ? `estudante:${estudante}|item:${item ?? "-"}` : null, values: { estudante, item, situacao, valor }, problems };
  },
  confirmFields: [
    { key: "assessmentVersionId", label: "Versão da avaliação (identificador)", kind: "text", required: true },
    { key: "schoolId", label: "Escola (identificador)", kind: "text", required: true },
  ],
  async apply(row, ctx, rpc) {
    const v = row.normalized ?? {};
    const { data, error } = await rpc("record_inst_assessment_result", {
      _base_id: null, _kind: "registro", _assessment_version: ctx.fields["assessmentVersionId"], _school: ctx.fields["schoolId"],
      _student: v["estudante"], _class: null, _item: v["item"] ?? null, _status: v["situacao"], _raw: v["valor"] ?? null,
      _source: `importação ${ctx.batchId} | ${ctx.sourceName} sha256:${ctx.sourceSha256} ${row.line_ref}${ctx.sourceRef ? ` | ${ctx.sourceRef}` : ""}`.slice(0, 500),
      _plan_key: `${ctx.fields["assessmentVersionId"]}:${row.identity_key}:${ctx.sourceSha256}`, _reason: null,
    });
    if (error) return { ok: false, message: error.message };
    return { ok: true, canonicalRef: String(data) };
  },
};


/**
 * DP externo — snapshot de vínculos funcionais. O arquivo é lido como XLSX real.
 * Esta etapa recebe e confere o leiaute; não cria pessoa, vínculo, lotação ou permissão.
 * Identificadores civis em claro nunca são persistidos no staging genérico.
 */
const dpStaffWorkbook: ImportAdapter = {
  id: "dp-quadro-funcional",
  version: 2,
  label: "DP externo — planilha de servidores (aba Servidores)",
  layoutStatus: "disponivel",
  layoutSource: "servidores-todos-2026-11-30.xlsx (leiaute conferido; arquivo pessoal não versionado)",
  accepts: ".xlsx",
  comparedFields: ["nome_norm", "cargo", "funcao", "lotacao", "vinculo"],
  parse() { throw new Error("Este formato exige arquivo Excel (.xlsx), não texto."); },
  async parseFile(buffer) {
    return dpStaffRowsToParsed(await parseDpStaffWorkbookAsync(buffer));
  },
  async preflightFile(buffer) {
    const a = await analyzeDpStaffWorkbook(buffer);
    return [
      `Registros: ${a.rows}; matrículas únicas: ${a.uniqueRegistrations}.`,
      `CPF: ${a.validCpfRows} válidos, ${a.invalidCpfRows} inválidos e ${a.missingCpfRows} ausentes.`,
      `CPFs repetidos: ${a.repeatedCpfGroups} grupos abrangendo ${a.repeatedCpfRows} registros (uma pessoa pode ter várias matrículas).`,
      `Variações de nome sem diferença após normalização: ${a.harmlessNameVariantGroups} grupos; divergências nominais reais: ${a.nameConflictGroups} grupos.`,
      `Possíveis correções inequívocas apenas nos dígitos verificadores: ${a.automaticDvCorrectionCandidates} registro(s); serão normalizadas no processamento seguro posterior.`,
    ];
  },
  applyFile: applyDpStaffWorkbookFile,
  normalize(row) {
    const matricula = normText(row.raw["matricula_norm"]);
    const nome = normText(row.raw["nome"]);
    const problems: string[] = [];
    if (!matricula) problems.push("Matrícula ausente ou inválida.");
    if (!nome) problems.push("Nome ausente.");
    const cpfStatus = normText(row.raw["cpf_status"]);
    return {
      identityKey: matricula ? `matricula:${matricula}` : null,
      values: {
        matricula, nome, nome_norm: normText(row.raw["nome_norm"]), categoria: normText(row.raw["categoria"]),
        qp_mec: normText(row.raw["qp_mec"]), cargo: normText(row.raw["cargo"]), funcao: normText(row.raw["funcao"]),
        lotacao: normText(row.raw["lotacao"]), vinculo: normText(row.raw["vinculo"]),
        admissao: normText(row.raw["admissao"]), nascimento: normText(row.raw["nascimento"]), cpf_status: cpfStatus,
      },
      problems,
    };
  },
};

const missing = (id: string, label: string): ImportAdapter => ({
  id, version: 1, label, layoutStatus: "leiaute-ausente", layoutSource: null, accepts: "", comparedFields: [],
  parse() { throw new Error(`O leiaute oficial de "${label}" não está disponível no SIGEM; nenhuma coluna é presumida.`); },
  normalize() { return { identityKey: null, values: {}, problems: ["Leiaute ausente."] }; },
});

export const IMPORT_ADAPTERS: readonly ImportAdapter[] = [
  censoEscolas,
  resultadoAvaliacao,
  missing("educacenso-matricula", "Educacenso — arquivo de migração"),
  missing("gpe", "GPE — integração sem contrato, nenhum arquivo aguardado (EXTERNAL_INTEGRATION_UNDEFINED · NO_ACTIVE_CONTRACT)"),
  // O DP externo permanece autoridade da origem funcional; o SIGEM registra snapshots com proveniência.
  // Ausência em uma planilha nunca significa desligamento; lotação textual não é convertida em vínculo escolar automaticamente.
  dpStaffWorkbook,
];
export const adapterById = (id: string) => IMPORT_ADAPTERS.find((a) => a.id === id) ?? null;
