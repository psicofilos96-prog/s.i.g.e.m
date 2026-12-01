import { describe, expect, it } from "vitest";
import { usesTeacherHome } from "./teacher-navigation";
import type { SessionAuthority } from "@/features/authority/session-authority";

const authority = (overrides: Record<string, unknown> = {}) => ({
  status: "signed-in",
  user: { id: "user-1" },
  sessionRevision: 1,
  person: { id: "person-1" },
  principal: null,
  followupSeat: null,
  capabilities: [{ capabilityId: "registrar-aula" }],
  ...overrides,
}) as unknown as SessionAuthority;

describe("Perfil Docente — seleção da página inicial", () => {
  it("usa a página inicial docente para pessoa natural com capacidade docente", () => {
    expect(usesTeacherHome(authority())).toBe(true);
  });

  it("não substitui a página inicial de conta institucional ou técnica", () => {
    expect(usesTeacherHome(authority({ principal: { id: "principal-1" } }))).toBe(false);
    expect(usesTeacherHome(authority({ person: null }))).toBe(false);
    expect(usesTeacherHome(authority({ followupSeat: { id: "seat-1" } }))).toBe(false);
  });

  it("não usa página docente sem capacidade de aula ou frequência", () => {
    expect(usesTeacherHome(authority({ capabilities: [{ capabilityId: "consultar-diario" }] }))).toBe(false);
  });

  it("preserva outras estações quando a pessoa também pode acessá-las", () => {
    expect(usesTeacherHome(authority({ capabilities: [
      { capabilityId: "registrar-aula" }, { capabilityId: "consultar-matricula-e-movimentacao" },
    ] }))).toBe(false);
  });
});
