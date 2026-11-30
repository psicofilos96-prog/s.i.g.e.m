import ExcelJS from "exceljs";
import { isValidCpf } from "@/lib/cpf";
import type { ApplyContext, ApplyResult, ParsedRow, Rpc } from "./import-engine";

export const DP_SHEET = "Servidores";
export const DP_HEADERS = [
  "Matrícula", "Nome", "Categoria", "QP/MEC", "Cargo", "Função", "Lotação", "Vínculo",
  "No analítico", "Admissão", "Nascimento", "Pasta", "Telefone", "E-mail", "Estado civil",
  "CTPS", "RG", "CPF", "PIS", "Endereço", "Bairro", "Município", "CEP", "UF",
  "Permutado", "Permuta com", "Local da permuta", "Permuta desde", "Observações",
] as const;

export type DpStaffRow = Readonly<{
  matricula: string;
  nome: string;
  categoria: string | null;
  qpMec: string | null;
  cargo: string | null;
  funcao: string | null;
  lotacao: string | null;
  vinculo: string | null;
  admissao: string | null;
  nascimento: string | null;
  cpf: string | null;
  pis: string | null;
  raw: Readonly<Record<string, string | null>>;
}>;

const text = (value: ExcelJS.CellValue | undefined): string | null => {
  if (value === null || value === undefined) return null;
  if (value instanceof Date) return value.toISOString().slice(0, 10);
  if (typeof value === "object") {
    if ("text" in value && typeof value.text === "string") return value.text.trim() || null;
    if ("result" in value) return text(value.result as ExcelJS.CellValue);
    if ("richText" in value && Array.isArray(value.richText)) return value.richText.map((x) => x.text).join("").trim() || null;
  }
  const v = String(value).trim();
  return v && v !== "—" ? v : null;
};

export const normalizeDpDate = (value: string | null): string | null => {
  if (!value) return null;
  const br = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(value);
  const iso = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!br && !iso) return null;
  const year = Number(br ? br[3] : iso![1]);
  const month = Number(br ? br[2] : iso![2]);
  const day = Number(br ? br[1] : iso![3]);
  const parsed = new Date(Date.UTC(year, month - 1, day));
  if (parsed.getUTCFullYear() !== year || parsed.getUTCMonth() !== month - 1 || parsed.getUTCDate() !== day) return null;
  return `${year.toString().padStart(4, "0")}-${month.toString().padStart(2, "0")}-${day.toString().padStart(2, "0")}`;
};

export function normalizeDpRegistration(value: string | null | undefined): string {
  const raw = (value ?? "").normalize("NFKC").trim().toLocaleUpperCase("pt-BR").replace(/\s+/g, "");
  // Matrículas numéricas com pontuação são comparáveis pelo conjunto de dígitos;
  // códigos alfanuméricos preservam letras e separadores, nunca viram apenas os dígitos finais.
  return /^[0-9./-]+$/.test(raw) ? raw.replace(/\D/g, "") : raw;
}

export function normalizeDpName(value: string | null | undefined): string {
  return (value ?? "").normalize("NFD").replace(/\p{Diacritic}/gu, "")
    .toLocaleLowerCase("pt-BR").replace(/[^\p{Letter}\p{Number}]+/gu, " ").trim().replace(/\s+/g, " ");
}

function normalizedDigits(value: string | null | undefined): string {
  return (value ?? "").replace(/\D/g, "");
}

function normalizedToken(value: string | null | undefined): string {
  return (value ?? "").normalize("NFKC").trim().toLocaleUpperCase("pt-BR").replace(/\s+/g, "");
}

/** Confirmação independente para possível correção de dígitos verificadores. */
export function hasMatchingIdentityCorroborator(candidate: DpStaffRow, canonical: DpStaffRow): boolean {
  if (normalizeDpName(candidate.nome) !== normalizeDpName(canonical.nome)) return false;
  const pairs = [
    [candidate.nascimento, canonical.nascimento],
    [normalizedDigits(candidate.pis), normalizedDigits(canonical.pis)],
    [normalizedToken(candidate.qpMec), normalizedToken(canonical.qpMec)],
  ] as const;
  let matched = false;
  for (const [left, right] of pairs) {
    if (left && right) {
      if (left !== right) return false;
      matched = true;
    }
  }
  return matched;
}

const cellText = (cell: ExcelJS.Cell): string | null => cell.text?.trim() || text(cell.value);

export async function parseDpStaffWorkbookAsync(buffer: ArrayBuffer): Promise<DpStaffRow[]> {
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(buffer);
  const sheet = workbook.getWorksheet(DP_SHEET);
  if (!sheet) throw new Error(`A planilha deve conter a aba "${DP_SHEET}".`);
  const headers = DP_HEADERS.map((_, i) => cellText(sheet.getRow(1).getCell(i + 1)));
  const nonEmptyHeaders = headers.filter(Boolean);
  if (new Set(nonEmptyHeaders).size !== nonEmptyHeaders.length) throw new Error("Leiaute DP incompatível. Há cabeçalhos duplicados.");
  const missing = DP_HEADERS.filter((h) => !headers.includes(h));
  if (missing.length) throw new Error(`Leiaute DP incompatível. Colunas ausentes: ${missing.join(", ")}.`);
  const index = new Map(headers.map((h, i) => [h!, i + 1]));
  const rows: DpStaffRow[] = [];
  const seenRegistrations = new Set<string>();
  for (let n = 2; n <= sheet.rowCount; n++) {
    const row = sheet.getRow(n);
    const raw: Record<string, string | null> = {};
    for (const h of DP_HEADERS) raw[h] = cellText(row.getCell(index.get(h)!));
    if (Object.values(raw).every((v) => !v)) continue;
    const matricula = raw["Matrícula"]?.trim() ?? "";
    const nome = raw["Nome"]?.trim() ?? "";
    if (!matricula) throw new Error(`Matrícula ausente na linha ${n}.`);
    if (!nome) throw new Error(`Nome ausente na linha ${n}.`);
    const registrationKey = normalizeDpRegistration(matricula);
    if (!registrationKey) throw new Error(`Matrícula sem formato reconhecível na linha ${n}.`);
    if (seenRegistrations.has(registrationKey)) throw new Error(`Matrícula repetida no arquivo na linha ${n}: ${matricula}.`);
    seenRegistrations.add(registrationKey);
    const cpf = raw["CPF"]?.replace(/\D/g, "") ?? null;
    rows.push({
      matricula, nome, categoria: raw["Categoria"] ?? null, qpMec: raw["QP/MEC"] ?? null, cargo: raw["Cargo"] ?? null,
      funcao: raw["Função"] ?? null, lotacao: raw["Lotação"] ?? null, vinculo: raw["Vínculo"] ?? null,
      admissao: normalizeDpDate(raw["Admissão"] ?? null), nascimento: normalizeDpDate(raw["Nascimento"] ?? null), cpf,
      pis: raw["PIS"] ?? null, raw,
    });
  }
  if (!rows.length) throw new Error("A aba Servidores não contém registros.");
  return rows;
}

export function dpStaffRowsToParsed(rows: readonly DpStaffRow[]): ParsedRow[] {
  return rows.map((r, i) => ({
    lineRef: `${DP_SHEET}:${i + 2}`,
    raw: {
      matricula: r.matricula,
      matricula_norm: normalizeDpRegistration(r.matricula),
      nome: r.nome,
      nome_norm: normalizeDpName(r.nome),
      categoria: r.categoria,
      qp_mec: r.qpMec,
      cargo: r.cargo,
      funcao: r.funcao,
      lotacao: r.lotacao,
      vinculo: r.vinculo,
      admissao: r.admissao,
      nascimento: r.nascimento,
      cpf_status: !r.cpf ? "ausente" : isValidCpf(r.cpf) ? "valido" : "invalido",
    },
  }));
}

export type DpIdentityPreflight = Readonly<{
  rows: number;
  uniqueRegistrations: number;
  validCpfRows: number;
  invalidCpfRows: number;
  missingCpfRows: number;
  repeatedCpfGroups: number;
  repeatedCpfRows: number;
  harmlessNameVariantGroups: number;
  nameConflictGroups: number;
  automaticDvCorrectionCandidates: number;
}>;

/** Análise transitória em memória: nenhum CPF ou nome é devolvido ou persistido. */
export async function analyzeDpStaffWorkbook(buffer: ArrayBuffer): Promise<DpIdentityPreflight> {
  const rows = await parseDpStaffWorkbookAsync(buffer);
  const cpfGroups = new Map<string, DpStaffRow[]>();
  const baseGroups = new Map<string, DpStaffRow[]>();
  let validCpfRows = 0, invalidCpfRows = 0, missingCpfRows = 0;
  for (const row of rows) {
    if (!row.cpf) { missingCpfRows++; continue; }
    if (isValidCpf(row.cpf)) validCpfRows++; else invalidCpfRows++;
    if (row.cpf.length === 11) {
      cpfGroups.set(row.cpf, [...(cpfGroups.get(row.cpf) ?? []), row]);
      const base = row.cpf.slice(0, 9);
      baseGroups.set(base, [...(baseGroups.get(base) ?? []), row]);
    }
  }
  let repeatedCpfGroups = 0, repeatedCpfRows = 0, harmlessNameVariantGroups = 0, nameConflictGroups = 0;
  for (const group of cpfGroups.values()) {
    if (group.length < 2) continue;
    repeatedCpfGroups++;
    repeatedCpfRows += group.length;
    const normalized = new Set(group.map((row) => normalizeDpName(row.nome)));
    if (normalized.size === 1 && new Set(group.map((row) => row.nome.trim())).size > 1) harmlessNameVariantGroups++;
    if (normalized.size > 1) nameConflictGroups++;
  }
  let automaticDvCorrectionCandidates = 0;
  for (const group of baseGroups.values()) {
    const valid = group.filter((row) => isValidCpf(row.cpf));
    const invalid = group.filter((row) => !isValidCpf(row.cpf));
    const validValues = new Set(valid.map((row) => row.cpf));
    const validNames = new Set(valid.map((row) => normalizeDpName(row.nome)));
    if (validValues.size !== 1 || validNames.size !== 1 || !valid.length || !invalid.length) continue;

    const canonicalName = [...validNames][0];
    const validIdentityRows = valid.filter((row) => normalizeDpName(row.nome) === canonicalName);
    for (const candidate of invalid) {
      if (normalizeDpName(candidate.nome) !== canonicalName) continue;
      // Módulo 11 + nove primeiros dígitos + nome não bastam para corrigir
      // automaticamente. Exigimos ao menos um corroborador independente e
      // recusamos qualquer divergência nos corroboradores disponíveis.
      if (validIdentityRows.length && validIdentityRows.every((row) => hasMatchingIdentityCorroborator(candidate, row))) {
        automaticDvCorrectionCandidates++;
      }
    }
  }
  return {
    rows: rows.length, uniqueRegistrations: new Set(rows.map((row) => normalizeDpRegistration(row.matricula))).size,
    validCpfRows, invalidCpfRows, missingCpfRows, repeatedCpfGroups, repeatedCpfRows,
    harmlessNameVariantGroups, nameConflictGroups, automaticDvCorrectionCandidates,
  };
}


export async function applyDpStaffWorkbookFile(
  buffer: ArrayBuffer,
  context: ApplyContext,
  rpc: Rpc,
): Promise<ApplyResult> {
  const rows = await parseDpStaffWorkbookAsync(buffer);
  const payload = rows.map((row, index) => ({
    row_no: index + 2,
    registration_raw: row.matricula,
    full_name: row.nome,
    category: row.categoria,
    qp_mec: row.qpMec,
    cargo: row.cargo,
    function_label: row.funcao,
    lotacao: row.lotacao,
    employment_link: row.vinculo,
    no_analitico: row.raw["No analítico"] ?? null,
    admission_date: row.admissao,
    birth_date: row.nascimento,
    cpf: row.cpf,
    pis: row.pis,
    permuted: row.raw["Permutado"] ?? null,
    permuta_with: row.raw["Permuta com"] ?? null,
    permuta_location: row.raw["Local da permuta"] ?? null,
    permuta_since: normalizeDpDate(row.raw["Permuta desde"] ?? null),
  }));
  const filenameDate = /(20\\d{2}-\\d{2}-\\d{2})/.exec(context.sourceName)?.[1];
  const referenceDate = filenameDate ?? new Date().toISOString().slice(0, 10);
  const response = await rpc("admin_import_dp_staff_snapshot", {
    _batch_id: context.batchId,
    _reference_date: referenceDate,
    _rows: payload,
  });
  if (response.error) return { ok: false, message: response.error.message };
  const summary = (response.data ?? {}) as Record<string, unknown>;
  const count = (key: string) => Number(summary[key] ?? 0).toLocaleString("pt-BR");
  return {
    ok: true,
    canonicalRef: `dp_staff_import_batches:${context.batchId}`,
    message: [
      `Snapshot importado: ${count("rows_total")} matrículas.`,
      `CPF válidos: ${count("cpf_valid_rows")}; ausentes: ${count("cpf_missing_rows")}; inválidos: ${count("cpf_invalid_rows")}.`,
      `Correções inequívocas pelo módulo 11: ${count("cpf_auto_corrected_rows")}.`,
      `Identidades novas: ${count("new_people")}; reutilizadas: ${count("reused_people")}.`,
      `Registros que exigem validação: ${count("validation_rows")}.`,
    ].join(" "),
  };
}
