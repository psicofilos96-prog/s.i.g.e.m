import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { IMPORT_ADAPTERS, adapterById } from "@/features/data-import/adapters";
import { ITEMS, evaluate } from "@/features/year-preparation/readiness-model";
import { BLOCKED_DEPENDENCIES } from "@/features/support/diagnostics-model";
import { stationAllowsPath } from "@/features/authority/station-navigation";

const read = (p: string) => readFileSync(p, "utf8");
describe("BC — DP externo é a autoridade funcional", () => {
  it("não existe módulo, menu ou perfil operacional de DP/RH", () => {
    const nav = read("src/config/navigation.ts");
    expect(nav).not.toContain("Departamento Pessoal");
    expect(nav).not.toContain("/departamento-pessoal");
    expect(read("src/features/authority/nav-capabilities.ts")).not.toContain('"/departamento-pessoal"');
    expect(read("src/features/institutional-admin/general-admin.ts")).not.toMatch(/\(RH\)/);
    expect(read("docs/guias-por-perfil-ba.md")).not.toMatch(/^\| RH \|/m);
    expect(read("src/routes/departamento-pessoal.tsx")).toContain('redirect({ to: "/profissionais" })');
    expect(stationAllowsPath("secretaria_escolar", "/profissionais/novo")).toBe(true);
    expect(stationAllowsPath("ciece", "/profissionais/novo")).toBe(true);
    expect(stationAllowsPath("ciece", "/importacoes")).toBe(false);
    expect(stationAllowsPath("secretaria_escolar", "/importacoes")).toBe(false);
    expect(stationAllowsPath("rh-profissionais-da-rede", "/profissionais/novo")).toBe(false);
  });
  it("readiness não exige perfil RH e DP fica bloqueado sem contrato", () => {
    expect(JSON.stringify(ITEMS)).not.toMatch(/\bRH\b/);
    const dp = evaluate({}).find((s) => s.id === "dp")!;
    expect(dp.state).toBe("BLOCKED");
    expect(dp.reason).toContain("DP_FILE_CONTRACT_PENDING");
  });
  it("DP é apenas fonte externa com parser XLSX; não cria módulo ou perfil RH", () => {
    const dp = adapterById("dp-quadro-funcional")!;
    expect(dp.layoutStatus).toBe("disponivel");
    expect(dp.accepts).toBe(".xlsx");
    expect(dp.parseFile).toBeTypeOf("function");
    expect(dp.preflightFile).toBeTypeOf("function");
    expect(dp.apply).toBeUndefined();
    const gpe = adapterById("gpe")!;
    expect(gpe.layoutStatus).toBe("leiaute-ausente");
    expect(gpe.comparedFields).toEqual([]);
    expect(() => gpe.parse("cpf;nome;cargo")).toThrow();
    expect(IMPORT_ADAPTERS.filter((a) => /dp|pessoal/i.test(a.id) && a.layoutStatus === "disponivel").map((a) => a.id)).toEqual(["dp-quadro-funcional"]);
  });
  it("GPE não é apresentado como arquivo aguardado", () => {
    expect(BLOCKED_DEPENDENCIES.map((b) => `${b.id} ${b.label}`).join()).not.toMatch(/GPE/);
    expect(JSON.stringify(ITEMS)).not.toMatch(/GPE/);
    for (const d of ["docs/release-candidate-ax.md", "docs/guias-por-perfil-ba.md"]) expect(read(d)).not.toMatch(/arquivo DP|DP\/GPE|; GPE;/);
  });
});
