import { describe, expect, it } from "vitest";
import { classifyStaffIdentity, isValidCpfDigits, type StaffIdentityPerson } from "./staff-identity-rules";

// CPFs sintéticos e verificados pelo módulo 11 (mesmo algoritmo da função SQL technical_cpf_valid).
const CPF_A = "14330371731"; // válido
const CPF_A_TYPO = "14330371730"; // mesmo CPF com último dígito digitado errado (inválido)
const CPF_B = "52998224725"; // válido, sem relação com CPF_A
const CPF_C_VALID = "16899535009"; // válido

const persons: StaffIdentityPerson[] = [
  { personId: "p-a", cpf: CPF_A, fullName: "Cíntia Coelho Peres", birthDate: "1980-04-10" },
  { personId: "p-b", cpf: CPF_B, fullName: "Maria Exemplo", birthDate: null },
];

describe("isValidCpfDigits (módulo 11)", () => {
  it("aceita CPFs com dígitos verificadores corretos", () => {
    expect(isValidCpfDigits(CPF_A)).toBe(true);
    expect(isValidCpfDigits(CPF_B)).toBe(true);
    expect(isValidCpfDigits(CPF_C_VALID)).toBe(true);
  });

  it("rejeita dígito verificador alterado e sequências repetidas", () => {
    expect(isValidCpfDigits(CPF_A_TYPO)).toBe(false);
    expect(isValidCpfDigits("11111111111")).toBe(false);
    expect(isValidCpfDigits("1233")).toBe(false);
    expect(isValidCpfDigits("abcdefghijk")).toBe(false);
  });
});

describe("classifyStaffIdentity", () => {
  it("CPF exato com nome equivalente por caixa e acento: vínculo com a pessoa existente", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 2, cpf: CPF_A, fullName: "CINTIA COELHO PERES", birthDate: "1980-04-10" },
      persons,
    );
    expect(decision).toEqual({ kind: "vinculo-existente", personId: "p-a" });
  });

  it("CPF exato com nome substancialmente diferente: validação manual, sem vincular", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 3, cpf: CPF_A, fullName: "Outra Pessoa", birthDate: null },
      persons,
    );
    expect(decision).toEqual({
      kind: "validacao-manual",
      motivo: "conflito-de-identidade",
      candidatosPessoaIds: ["p-a"],
    });
  });

  it("CPF exato com data de nascimento contraditória: validação manual", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 4, cpf: CPF_A, fullName: "Cíntia Coelho Peres", birthDate: "1991-01-01" },
      persons,
    );
    expect(decision.kind).toBe("validacao-manual");
  });

  it("CPF válido sem correspondência e nome novo: pessoa nova", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 5, cpf: CPF_C_VALID, fullName: "Servidor Novo", birthDate: "1975-05-05" },
      persons,
    );
    expect(decision).toEqual({ kind: "pessoa-nova" });
  });

  it("CPF válido sem correspondência, mas com nome já existente em outro CPF: homônimo, não cria", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 6, cpf: CPF_C_VALID, fullName: "Maria Exemplo", birthDate: null },
      persons,
    );
    expect(decision).toEqual({
      kind: "validacao-manual",
      motivo: "homonimo-possivel",
      candidatosPessoaIds: ["p-b"],
    });
  });

  it("CPF com um dígito errado, nome e nascimento iguais ao registro: corrige pelo módulo 11", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 7, cpf: CPF_A_TYPO, fullName: "Cintia Coelho Peres", birthDate: "1980-04-10" },
      persons,
    );
    expect(decision).toEqual({
      kind: "correcao-cpf-automatica",
      personId: "p-a",
      cpfRecebido: CPF_A_TYPO,
      cpfCorrigido: CPF_A,
    });
  });

  it("CPF com um dígito errado mas sem data de nascimento: não corrige sozinho, pede validação", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 8, cpf: CPF_A_TYPO, fullName: "Cintia Coelho Peres", birthDate: null },
      persons,
    );
    expect(decision).toEqual({
      kind: "validacao-manual",
      motivo: "cpf-invalido",
      candidatosPessoaIds: ["p-a"],
    });
  });

  it("CPF inválido sem vizinho de um dígito: validação manual, sem candidatos", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 9, cpf: "12345678901", fullName: "Alguém", birthDate: null },
      persons,
    );
    expect(decision).toEqual({ kind: "validacao-manual", motivo: "cpf-invalido", candidatosPessoaIds: [] });
  });

  it("CPF ausente ou com tamanho errado nunca cria pessoa", () => {
    expect(classifyStaffIdentity({ sourceLine: 10, cpf: null, fullName: "Sem CPF", birthDate: null }, persons))
      .toEqual({ kind: "validacao-manual", motivo: "cpf-ausente", candidatosPessoaIds: [] });
    expect(classifyStaffIdentity({ sourceLine: 11, cpf: "1234567", fullName: "CPF curto", birthDate: null }, persons))
      .toEqual({ kind: "validacao-manual", motivo: "cpf-tamanho-invalido", candidatosPessoaIds: [] });
  });

  it("máscara no CPF de entrada não altera a classificação", () => {
    const decision = classifyStaffIdentity(
      { sourceLine: 12, cpf: "143.303.717-31", fullName: "Cíntia Coelho Peres", birthDate: "1980-04-10" },
      persons,
    );
    expect(decision).toEqual({ kind: "vinculo-existente", personId: "p-a" });
  });
});
