import ExcelJS from "exceljs";
import { isValidCpf } from "@/lib/cpf";
import type { ParsedRow } from "./import-engine";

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

const dateIso = (value: string | null): string | null => {
  if (!value) return null;
  const br = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(value);
  if (br) return `${br[3]}-${br[2]}-${br[1]}`;
  if (/^\d{4}-\d{2}-\d{2}$/.test(value)) return value;
  return null;
};

export function normalizeDpName(value: string | null | undefined): string {
  return (value ?? "").normalize("NFD").replace(/\p{Diacritic}/gu, "")
    .toLocaleLowerCase("pt-BR").replace(/[^\p{Letter}\p{Number}]+/gu, " ").trim().replace(/\s+/g, " ");
}

export async function parseDpStaffWorkbookAsync(buffer: ArrayBuffer): Promise<DpStaffRow[]> {
  const workbook = new ExcelJS.Workbook();
  await workbook.xlsx.load(buffer);
  const sheet = workbook.getWorksheet(DP_SHEET);
  if (!sheet) throw new Error(`A planilha deve conter a aba "${DP_SHEET}".`);
  const headers = DP_HEADERS.map((_, i) => text(sheet.getRow(1).getCell(i + 1).value));
  const missing = DP_HEADERS.filter((h) => !headers.includes(h));
  if (missing.length) throw new Error(`Leiaute DP incompatível. Colunas ausentes: ${missing.join(", ")}.`);
  const index = new Map(headers.map((h, i) => [h!, i + 1]));
  const rows: DpStaffRow[] = [];
  const seenRegistrations = new Set<string>();
  for (let n = 2; n <= sheet.rowCount; n++) {
    const row = sheet.getRow(n);
    const raw: Record<string, string | null> = {};
    for (const h of DP_HEADERS) raw[h] = text(row.getCell(index.get(h)!).value);
    if (Object.values(raw).every((v) => !v)) continue;
    const matricula = raw["Matrícula"]?.trim() ?? "";
    const nome = raw["Nome"]?.trim() ?? "";
    if (!matricula) throw new Error(`Matrícula ausente na linha ${n}.`);
    if (!nome) throw new Error(`Nome ausente na linha ${n}.`);
    const registrationKey = matricula.replace(/\D/g, "");
    if (!registrationKey) throw new Error(`Matrícula sem dígitos reconhecíveis na linha ${n}.`);
    if (seenRegistrations.has(registrationKey)) throw new Error(`Matrícula repetida no arquivo na linha ${n}: ${matricula}.`);
    seenRegistrations.add(registrationKey);
    const cpf = raw["CPF"]?.replace(/\D/g, "") ?? null;
    rows.push({
      matricula, nome, categoria: raw["Categoria"], qpMec: raw["QP/MEC"], cargo: raw["Cargo"],
      funcao: raw["Função"], lotacao: raw["Lotação"], vinculo: raw["Vínculo"],
      admissao: dateIso(raw["Admissão"]), nascimento: dateIso(raw["Nascimento"]), cpf,
      pis: raw["PIS"], raw,
    });
  }
  if (!rows.length) throw new Error("A aba Servidores não contém registros.");
  return rows;
}

export function dpStaffRowsToParsed(rows: readonly DpStaffRow[]): ParsedRow[] {
  return rows.map((r, i) => ({
    lineRef: `${DP_SHEET}:${i + 2}`,
    raw: {
      matricula: r.matricula, matricula_norm: r.matricula.replace(/\D/g, ""),
      nome: r.nome, nome_norm: normalizeDpName(r.nome), categoria: r.categoria, qp_mec: r.qpMec,
      cargo: r.cargo, funcao: r.funcao, lotacao: r.lotacao, vinculo: r.vinculo,
      admissao: r.admissao, nascimento: r.nascimento, cpf: r.cpf,
      cpf_status: !r.cpf ? "ausente" : isValidCpf(r.cpf) ? "valido" : "invalido",
      // CPF, PIS, telefone, e-mail, endereço, RG, CTPS e demais dados pessoais não entram no staging genérico.\n      // A reconciliação sensível deverá ocorrer no servidor, via HMAC, sem persistir identificadores em claro.\n      categoria: r.categoria, qp_mec: r.qpMec, cargo: r.cargo, funcao: r.funcao, lotacao: r.lotacao,\n      vinculo: r.vinculo, admissao: r.admissao, nascimento: r.nascimento, cpf_status: !r.cpf ? "ausente" : isValidCpf(r.cpf) ? "valido" : "invalido",
    },
  }));
}
