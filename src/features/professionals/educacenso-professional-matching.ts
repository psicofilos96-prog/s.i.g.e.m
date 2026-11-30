import { isValidCpf } from "@/lib/cpf";
/**
 * Frente D — matching determinístico e auditável de profissionais (puro, sem gravação).
 * Pessoa ≠ vínculo ≠ cargo ≠ função ≠ lotação ≠ atuação ≠ regência ≠ capability.
 * CPF só entra como fingerprint (função injetada pelo pipeline seguro, com segredo de sessão);
 * nenhuma saída deste módulo contém CPF, nome completo, contato ou dado bancário.
 */
export type Fingerprint = (sensitive: string) => string;

export type SourceProfessionalRow = {
  locator: string; // arquivo/aba/linha
  cpf?: string | null;
  name?: string | null;
  functionalRegistration?: string | null; // matrícula pertence ao VÍNCULO
  role?: string | null; // cargo
  fn?: string | null; // função
  schoolInep?: string | null; // lotação
  sector?: string | null; // lotação em setor da SEMED
  validFrom?: string | null;
  validUntil?: string | null;
  declaredClassCode?: string | null; // "turma de atuação": só catalogada, nunca vira regência
};

export type ExistingPerson = { personId: string; cpfFingerprint: string | null };

export type StagedLink = { linkKey: string; registration: string | null; role: string | null; validFrom: string | null; validUntil: string | null; locators: string[] };
export type StagedPosting = { linkKey: string; target: { kind: "escola"; schoolId: string } | { kind: "setor"; sector: string }; fn: string | null; validFrom: string | null; validUntil: string | null; locator: string };
export type StagedPerson = { personKey: string; personId: string | null; links: StagedLink[]; postings: StagedPosting[]; declaredClassCodes: string[] };

export type ReconciliationIssue = { locator: string; code: string; ref?: string };

const clean = (v: string | null | undefined) => (v && v.trim() ? v.trim() : null);
const digits = (v: string | null | undefined) => (v ? v.replace(/\D/g, "") : "");

/** Comparação nominal sem diferenças meramente ortográficas de caixa, acento ou pontuação. */
export function normalizeProfessionalName(value: string | null | undefined): string {
  return (value ?? "")
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLocaleLowerCase("pt-BR")
    .replace(/[^\p{Letter}\p{Number}]+/gu, " ")
    .trim()
    .replace(/\s+/g, " ");
}

export const validCpf = isValidCpf;

export function stageProfessionals(input: {
  rows: SourceProfessionalRow[];
  fingerprint: Fingerprint;
  existing: readonly ExistingPerson[];
  knownIneps: ReadonlySet<string>;
}): { persons: StagedPerson[]; issues: ReconciliationIssue[]; stats: Record<string, number> } {
  const issues: ReconciliationIssue[] = [];
  const byFp = new Map(input.existing.filter((p) => p.cpfFingerprint).map((p) => [p.cpfFingerprint!, p.personId]));
  const persons = new Map<string, StagedPerson>();
  const nameFp = new Map<string, Set<string>>();
  const namesByFingerprint = new Map<string, Set<string>>();

  // Correção automática estrita: mesma base de 9 dígitos, mesmo nome normalizado,
  // e um CPF válido contra outro inválido. Erro nos 9 dígitos-base nunca é inferido.
  const cpfGroups = new Map<string, SourceProfessionalRow[]>();
  for (const row of input.rows) {
    const rawCpf = digits(row.cpf);
    if (rawCpf.length !== 11) continue;
    const base = rawCpf.slice(0, 9);
    cpfGroups.set(base, [...(cpfGroups.get(base) ?? []), row]);
  }
  const correctedCpfByLocator = new Map<string, string>();
  for (const [base, group] of cpfGroups) {
    const validRows = group.filter((row) => validCpf(digits(row.cpf)));
    const invalidRows = group.filter((row) => !validCpf(digits(row.cpf)));
    const validValues = [...new Set(validRows.map((row) => digits(row.cpf)))];
    if (validValues.length !== 1 || !validRows.length || !invalidRows.length) continue;
    const canonicalCpf = validValues[0]!;
    const canonicalNames = new Set(validRows.map((row) => normalizeProfessionalName(row.name)).filter(Boolean));
    if (canonicalNames.size !== 1) continue;
    const canonicalName = [...canonicalNames][0]!;
    for (const row of invalidRows) {
      if (digits(row.cpf).slice(0, 9) === base && normalizeProfessionalName(row.name) === canonicalName) {
        correctedCpfByLocator.set(row.locator, canonicalCpf);
      }
    }
  }

  for (const r of input.rows) {
    const sourceCpf = digits(r.cpf);
    const correctedCpf = correctedCpfByLocator.get(r.locator);
    const cpf = correctedCpf ?? sourceCpf;
    // Sem CPF válido não há chave segura: nome sozinho nunca casa (risco de homônimo).
    if (!cpf) { issues.push({ locator: r.locator, code: "cpf-ausente-sem-chave-segura" }); continue; }
    if (!validCpf(cpf)) { issues.push({ locator: r.locator, code: "cpf-invalido", ref: input.fingerprint(cpf).slice(0, 12) }); continue; }
    if (correctedCpf) issues.push({ locator: r.locator, code: "cpf-corrigido-automaticamente-por-dv", ref: input.fingerprint(cpf).slice(0, 12) });
    const fp = input.fingerprint(cpf);
    const nm = normalizeProfessionalName(r.name);
    if (nm) {
      (nameFp.get(nm) ?? nameFp.set(nm, new Set()).get(nm)!).add(fp);
      (namesByFingerprint.get(fp) ?? namesByFingerprint.set(fp, new Set()).get(fp)!).add(nm);
    }
    let p = persons.get(fp);
    if (!p) { p = { personKey: fp, personId: byFp.get(fp) ?? null, links: [], postings: [], declaredClassCodes: [] }; persons.set(fp, p); }
    const reg = clean(r.functionalRegistration);
    const role = clean(r.role);
    if (!reg) issues.push({ locator: r.locator, code: "matricula-ausente", ref: fp.slice(0, 12) });
    // Vínculo: matrícula quando existe; sem matrícula, cargo+início (nunca funde com vínculo de matrícula).
    const linkKey = reg ? `mat:${reg}` : `sem-mat:${role ?? "?"}:${clean(r.validFrom) ?? "?"}`;
    let link = p.links.find((l) => l.linkKey === linkKey);
    if (!link) { link = { linkKey, registration: reg, role, validFrom: clean(r.validFrom), validUntil: clean(r.validUntil), locators: [] }; p.links.push(link); }
    else if (link.role !== role) issues.push({ locator: r.locator, code: "cargo-divergente-no-mesmo-vinculo", ref: fp.slice(0, 12) });
    link.locators.push(r.locator);
    const inep = clean(r.schoolInep);
    const sector = clean(r.sector);
    if (inep) {
      if (!input.knownIneps.has(inep)) issues.push({ locator: r.locator, code: "escola-inexistente" });
      else p.postings.push({ linkKey, target: { kind: "escola", schoolId: `inep-${inep}` }, fn: clean(r.fn), validFrom: clean(r.validFrom), validUntil: clean(r.validUntil), locator: r.locator });
    } else if (sector) {
      p.postings.push({ linkKey, target: { kind: "setor", sector }, fn: clean(r.fn), validFrom: clean(r.validFrom), validUntil: clean(r.validUntil), locator: r.locator });
    } else issues.push({ locator: r.locator, code: "lotacao-ausente", ref: fp.slice(0, 12) });
    const cc = clean(r.declaredClassCode);
    if (cc && !p.declaredClassCodes.includes(cc)) p.declaredClassCodes.push(cc);
  }
  let homonyms = 0;
  for (const set of nameFp.values()) if (set.size > 1) homonyms += set.size;
  for (const [fp, names] of namesByFingerprint) {
    if (names.size > 1) {
      const person = persons.get(fp);
      for (const locator of person?.links.flatMap((link) => link.locators) ?? []) {
        issues.push({ locator, code: "nome-divergente-na-mesma-identidade", ref: fp.slice(0, 12) });
      }
    }
  }
  const list = [...persons.values()];
  for (const p of list) if (!p.personId) issues.push({ locator: p.links[0]?.locators[0] ?? "?", code: "pessoa-nao-cadastrada", ref: p.personKey.slice(0, 12) });
  return {
    persons: list,
    issues,
    stats: {
      pessoas: list.length,
      pessoasCadastradas: list.filter((p) => p.personId).length,
      vinculos: list.reduce((n, p) => n + p.links.length, 0),
      lotacoes: list.reduce((n, p) => n + p.postings.length, 0),
      regencias: 0, // nunca inferida
      homonimosDistinguidosPorCpf: homonyms,
      erros: issues.length,
    },
  };
}

/** Relatório publicável: só contagens e códigos; nenhum fingerprint, nome ou CPF. */
export function aggregateReport(r: ReturnType<typeof stageProfessionals>) {
  const byCode: Record<string, number> = {};
  for (const i of r.issues) byCode[i.code] = (byCode[i.code] ?? 0) + 1;
  return { stats: r.stats, issuesByCode: byCode };
}
