import { normalizeDpName } from "./dp-staff-workbook";

/**
 * Regras de identidade para a importação de servidores feita pelo administrador.
 * Puro: não acessa banco, não recebe nem devolve dados além dos necessários e não persiste nada.
 * CPF fica somente em memória durante a chamada; o resultado usa apenas identificadores internos.
 */

/** Verificação de dígitos do CPF (módulo 11), igual à função SQL technical_cpf_valid. */
export function isValidCpfDigits(digits: string): boolean {
  if (!/^\d{11}$/.test(digits) || /^(\d)\1{10}$/.test(digits)) return false;
  const n = Array.from(digits, Number);
  const checkDigit = (length: number): number => {
    let sum = 0;
    for (let i = 0; i < length; i += 1) sum += n[i]! * (length + 1 - i);
    const r = (sum * 10) % 11;
    return r === 10 ? 0 : r;
  };
  return checkDigit(9) === n[9] && checkDigit(10) === n[10];
}

function differsByOneDigit(a: string, b: string): boolean {
  if (a.length !== 11 || b.length !== 11) return false;
  let diff = 0;
  for (let i = 0; i < 11; i += 1) if (a[i] !== b[i]) diff += 1;
  return diff === 1;
}

export type StaffIdentityPerson = Readonly<{
  personId: string;
  cpf: string;
  fullName: string;
  birthDate: string | null;
}>;

export type StaffImportRow = Readonly<{
  sourceLine: number;
  cpf: string | null;
  fullName: string;
  birthDate: string | null;
}>;

export type StaffIdentityDecision =
  | Readonly<{ kind: "vinculo-existente"; personId: string }>
  | Readonly<{ kind: "pessoa-nova" }>
  | Readonly<{ kind: "correcao-cpf-automatica"; personId: string; cpfRecebido: string; cpfCorrigido: string }>
  | Readonly<{
      kind: "validacao-manual";
      motivo: "cpf-ausente" | "cpf-tamanho-invalido" | "conflito-de-identidade" | "homonimo-possivel" | "cpf-invalido";
      candidatosPessoaIds: readonly string[];
    }>;

function namesEquivalent(a: string, b: string): boolean {
  const na = normalizeDpName(a);
  const nb = normalizeDpName(b);
  return na.length > 0 && na === nb;
}

/** Datas ausentes não contradizem; datas presentes e diferentes contradizem. */
function birthDatesCompatible(a: string | null, b: string | null): boolean {
  return a === null || b === null || a === b;
}

/** Correção automática exige data de nascimento nos dois lados, para evidência forte. */
function birthDatesMatchStrictly(a: string | null, b: string | null): boolean {
  return a !== null && b !== null && a === b;
}

/**
 * Classifica uma linha da planilha em relação às pessoas já conhecidas.
 * Ausência de CPF ou CPF inválido nunca cria pessoa automaticamente.
 * Ausência de linha na planilha não é tratada aqui: significa nada (nenhum desligamento).
 */
export function classifyStaffIdentity(
  row: StaffImportRow,
  persons: readonly StaffIdentityPerson[],
): StaffIdentityDecision {
  const cpf = (row.cpf ?? "").replace(/\D/g, "");

  if (cpf.length === 0) {
    return { kind: "validacao-manual", motivo: "cpf-ausente", candidatosPessoaIds: [] };
  }
  if (cpf.length !== 11) {
    return { kind: "validacao-manual", motivo: "cpf-tamanho-invalido", candidatosPessoaIds: [] };
  }

  const exact = persons.find((p) => p.cpf === cpf);
  if (exact) {
    if (namesEquivalent(row.fullName, exact.fullName) && birthDatesCompatible(row.birthDate, exact.birthDate)) {
      return { kind: "vinculo-existente", personId: exact.personId };
    }
    return {
      kind: "validacao-manual",
      motivo: "conflito-de-identidade",
      candidatosPessoaIds: [exact.personId],
    };
  }

  if (isValidCpfDigits(cpf)) {
    // CPF válido sem correspondência exata: se outra pessoa tem o mesmo nome, não é seguro concluir.
    const homonyms = persons.filter((p) => namesEquivalent(row.fullName, p.fullName));
    if (homonyms.length > 0) {
      return {
        kind: "validacao-manual",
        motivo: "homonimo-possivel",
        candidatosPessoaIds: homonyms.map((p) => p.personId),
      };
    }
    return { kind: "pessoa-nova" };
  }

  // CPF com dígito verificador inválido: procura um CPF válido que difira em exatamente um dígito.
  const neighbors = persons.filter((p) => isValidCpfDigits(p.cpf) && differsByOneDigit(p.cpf, cpf));
  if (neighbors.length === 1) {
    const [only] = neighbors;
    if (namesEquivalent(row.fullName, only!.fullName) && birthDatesMatchStrictly(row.birthDate, only!.birthDate)) {
      return {
        kind: "correcao-cpf-automatica",
        personId: only!.personId,
        cpfRecebido: cpf,
        cpfCorrigido: only!.cpf,
      };
    }
  }
  return {
    kind: "validacao-manual",
    motivo: "cpf-invalido",
    candidatosPessoaIds: neighbors.map((p) => p.personId),
  };
}
