import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";

const source = readFileSync("src/features/teacher-diary/teacher-labels.ts", "utf8");

describe("Perfil Docente — rótulos institucionais", () => {
  it("só consulta rótulos após autoridade pessoal confirmada", () => {
    expect(source).toContain("authority.status === \"signed-in\" && !!authority.person");
    expect(source).toContain("authority.sessionRevision");
  });

  it("usa a data consultada e a mesma referência temporal para todas as turmas", () => {
    expect(source).toContain("const knownAt = new Date().toISOString()");
    expect(source).toContain("_valid_on: on, _known_at: knownAt");
  });

  it("valida respostas e não transforma falha em rótulo inventado", () => {
    expect(source).toContain("parseBoundary");
    expect(source).toContain("Turma sem nome disponível");
    expect(source).toContain("if (response.error) throw response.error");
    expect(source).toContain("if (labels.error) throw labels.error");
  });

  it("consulta apenas o catálogo homologado de elementos curriculares", () => {
    expect(source).toContain('"elemento-de-matriz-curricular"');
    expect(source).toContain('.eq("status", "homologada")');
  });

  it("não grava dados nem consulta CPF/documentos", () => {
    expect(source).not.toContain(".insert(");
    expect(source).not.toContain(".update(");
    expect(source).not.toContain(".upsert(");
    expect(source).not.toContain(".delete(");
    expect(source).not.toMatch(/cpf|documento|endereco/i);
  });
});
