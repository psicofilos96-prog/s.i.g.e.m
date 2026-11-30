import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { adapterById } from "@/features/data-import/adapters";
import { ITEMS, evaluate } from "@/features/year-preparation/readiness-model";
import { BLOCKED_DEPENDENCIES } from "@/features/support/diagnostics-model";

const read = (p: string) => readFileSync(p, "utf8");
describe("BC — DP externo é a autoridade funcional", () => {
  it("nenhum menu/guia atual anuncia módulo ou perfil RH", () => {
    expect(read("src/config/navigation.ts")).not.toMatch(/\bRH\b|Vida funcional|recursos humanos/i);
    expect(read("src/features/institutional-admin/general-admin.ts")).not.toMatch(/\(RH\)/);
    expect(read("docs/guias-por-perfil-ba.md")).not.toMatch(/^\| RH \|/m);
  });
  it("a rota histórica de DP redireciona e não mantém uma tela operacional", () => {
    const route = read("src/routes/departamento-pessoal.tsx");
    expect(route).toContain('redirect({ to: "/profissionais" })');
    expect(route).not.toContain("FunctionalLifePage");
  });
  it("readiness não exige perfil RH e DP fica bloqueado sem contrato", () => {
    expect(JSON.stringify(ITEMS)).not.toMatch(/\bRH\b/);
    const dp = evaluate({}).find((s) => s.id === "dp")!;
    expect(dp.state).toBe("BLOCKED");
    expect(dp.reason).toContain("DP_FILE_CONTRACT_PENDING");
  });
  it("o DP é origem externa e a planilha XLSX tem parser real; GPE continua sem contrato", () => {
    const dp = adapterById("dp-quadro-funcional")!;
    expect(dp.layoutStatus).toBe("disponivel");
    expect(dp.accepts).toBe(".xlsx");
    expect(dp.parseFile).toBeTypeOf("function");
    expect(dp.preflightFile).toBeTypeOf("function");
    const gpe = adapterById("gpe")!;
    expect(gpe.layoutStatus).toBe("leiaute-ausente");
    expect(gpe.comparedFields).toEqual([]);
    expect(() => gpe.parse("cpf;nome;cargo")).toThrow();
  });
  it("GPE não é apresentado como arquivo aguardado", () => {
    expect(BLOCKED_DEPENDENCIES.map((b) => `${b.id} ${b.label}`).join()).not.toMatch(/GPE/);
    expect(JSON.stringify(ITEMS)).not.toMatch(/GPE/);
    for (const d of ["docs/release-candidate-ax.md", "docs/guias-por-perfil-ba.md"]) expect(read(d)).not.toMatch(/arquivo DP|DP\/GPE|; GPE;/);
  });
});
