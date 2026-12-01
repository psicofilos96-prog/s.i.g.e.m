import { describe, expect, it } from "vitest";
import { resolveDpIdentityResults, type DpCpfLookupResult } from "./dp-identity-reconciliation";

const row = (sourceLine: number, fullName: string) => ({ sourceLine, fullName });
const lookup = (overrides: Partial<DpCpfLookupResult> = {}): DpCpfLookupResult => ({
  sourceLine: 2, outcome: "encontrado", personId: "person-1", canonicalName: "João da Silva", ...overrides,
});

describe("reconciliação de identidade DP por resultado CPF-HMAC", () => {
  it("confirma a mesma pessoa quando nome difere apenas em caixa, acento e espaços", () => {
    expect(resolveDpIdentityResults([row(2, " JOAO   DA SILVA ")], [lookup()])).toEqual([
      { sourceLine: 2, status: "identidade-confirmada", personRef: "person-1", nameEquivalent: true },
    ]);
  });

  it("preserva a pessoa encontrada, mas exige conferência para divergência nominal real", () => {
    expect(resolveDpIdentityResults([row(2, "João Pedro da Silva")], [lookup()])).toEqual([
      { sourceLine: 2, status: "conflito-nominal", personRef: "person-1", nameEquivalent: false },
    ]);
  });

  it("classifica CPF sem correspondência como identidade nova, sem criar pessoa", () => {
    expect(resolveDpIdentityResults([row(2, "Maria")], [lookup({ outcome: "nao-encontrado", personId: null, canonicalName: null })])[0]?.status)
      .toBe("identidade-nova");
  });

  it("não resolve automaticamente CPF associado a mais de uma pessoa", () => {
    expect(resolveDpIdentityResults([row(2, "Maria")], [lookup({ outcome: "conflito", personId: null, canonicalName: null })])[0]?.status)
      .toBe("conflito-de-identidade");
  });

  it("não aceita resultado incompleto, duplicado ou fora da fonte", () => {
    expect(() => resolveDpIdentityResults([row(2, "Maria")], [])).toThrow("dp-identity:incomplete-lookup-results");
    expect(() => resolveDpIdentityResults([row(2, "Maria")], [lookup(), lookup()])).toThrow("dp-identity:duplicate-lookup-result");
    expect(() => resolveDpIdentityResults([row(2, "Maria")], [lookup({ sourceLine: 3 })])).toThrow("dp-identity:unknown-source-line");
  });

  it("não inclui identificador civil no contrato nem no resultado", () => {
    const result = resolveDpIdentityResults([row(2, "Maria")], [lookup({ outcome: "nao-encontrado", personId: null, canonicalName: null })]);
    expect(JSON.stringify(result)).not.toMatch(/cpf|pis|\d{11}/i);
  });
});
