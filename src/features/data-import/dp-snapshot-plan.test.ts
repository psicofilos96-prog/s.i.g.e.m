import { describe, expect, it } from "vitest";
import { buildDpSnapshotPlan, type DpSnapshotComparable, type DpSnapshotSourceRow } from "./dp-snapshot-plan";

const previous = (overrides: Partial<DpSnapshotComparable> & { ref?: string } = {}) => ({
  registration: "1540-7", fullName: "João da Silva", category: "Efetivo", qpMec: "QP-01",
  cargo: "Professor", functionName: "Docente", workplace: "Escola A", employmentType: "Estatutário",
  admissionDate: "2010-02-01", ref: "vinculo-1", ...overrides,
});
const source = (overrides: Partial<DpSnapshotSourceRow> = {}) => ({
  registration: "1540-7", fullName: "JOAO DA SILVA", category: "Efetivo", qpMec: "QP-01",
  cargo: "Professor", functionName: "Docente", workplace: "Escola A", employmentType: "Estatutário",
  admissionDate: "2010-02-01", sourceLine: 2, ...overrides,
});

describe("plano de comparação do snapshot DP", () => {
  it("considera equivalentes diferenças apenas de caixa, acento e espaços", () => {
    const plan = buildDpSnapshotPlan([source()], [previous()]);
    expect(plan.items[0]).toMatchObject({ status: "inalterado", previousRef: "vinculo-1", changedFields: [] });
  });

  it("identifica alteração funcional sem sobrescrever a versão anterior", () => {
    const plan = buildDpSnapshotPlan([source({ workplace: "Escola B", cargo: "Professor II" })], [previous()]);
    expect(plan.items[0]?.status).toBe("alterado");
    expect(plan.items[0]?.changedFields).toEqual(["cargo", "workplace"]);
    expect(plan.items[0]?.previousRef).toBe("vinculo-1");
  });

  it("classifica matrícula nova como proposta, não como vínculo criado", () => {
    const plan = buildDpSnapshotPlan([source({ registration: "200-1" })], [previous()]);
    expect(plan.items[0]?.status).toBe("novo");
    expect(plan.items[0]?.previousRef).toBeNull();
  });

  it("distingue matrícula ausente de duplicidade na fonte", () => {
    const plan = buildDpSnapshotPlan([source({ registration: "  " })], [previous()]);
    expect(plan.items[0]?.status).toBe("sem-matricula");
    expect(plan.counts["sem-matricula"]).toBe(1);
    expect(plan.counts["duplicado-na-fonte"]).toBe(0);
  });

  it("bloqueia matrículas duplicadas na fonte e conflitos de chave anterior", () => {
    const duplicate = buildDpSnapshotPlan([source(), source({ sourceLine: 3 })], [previous()]);
    expect(duplicate.counts["duplicado-na-fonte"]).toBe(2);
    const conflict = buildDpSnapshotPlan([source()], [previous(), previous({ ref: "vinculo-2" })]);
    expect(conflict.items[0]?.status).toBe("conflito-de-identidade");
  });

  it("ausência no snapshot gera apenas pendência, nunca encerramento ou exclusão", () => {
    const plan = buildDpSnapshotPlan([], [previous()]);
    expect(plan.items).toEqual([]);
    expect(plan.absentFromSource).toEqual([{ registrationKey: "15407", previousRef: "vinculo-1" }]);
  });

  it("não cria pendências duplicadas para chaves ambíguas no histórico", () => {
    const plan = buildDpSnapshotPlan([], [previous(), previous({ ref: "vinculo-2" })]);
    expect(plan.absentFromSource).toEqual([]);
  });

  it("não inclui CPF, PIS, endereço ou contato no plano de comparação", () => {
    const plan = buildDpSnapshotPlan([source()], [previous()]);
    const serialized = JSON.stringify(plan);
    expect(serialized).not.toMatch(/cpf|pis|endereco|telefone|email/i);
    expect(serialized).not.toContain("João da Silva");
  });
});
