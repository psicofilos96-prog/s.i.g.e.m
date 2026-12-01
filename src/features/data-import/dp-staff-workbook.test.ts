import ExcelJS from "exceljs";
import { describe, expect, it } from "vitest";
import { analyzeDpStaffWorkbook, DP_HEADERS, DP_SHEET, dpStaffRowsToParsed, normalizeDpRegistration, parseDpStaffWorkbookAsync } from "./dp-staff-workbook";

async function workbookBuffer(rows: string[][]): Promise<ArrayBuffer> {
  const workbook = new ExcelJS.Workbook();
  const sheet = workbook.addWorksheet(DP_SHEET);
  sheet.addRow([...DP_HEADERS]);
  rows.forEach((row) => sheet.addRow(row));
  const buffer = await workbook.xlsx.writeBuffer();
  const bytes = new Uint8Array(buffer);
  return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
}

function sourceRow(overrides: Record<string, string> = {}) {
  const values: Record<string, string> = {
    "Matrícula": "1540-7", "Nome": "João Exemplo", "Categoria": "Efetivo",
    "QP/MEC": "QP-001", "Cargo": "Professor", "Função": "Docente", "Lotação": "Escola A",
    "Vínculo": "Estatutário", "No analítico": "", "Admissão": "01/02/2010",
    "Nascimento": "10/03/1980", "Pasta": "123", "Telefone": "22999999999", "E-mail": "privado@example.test",
    "Estado civil": "", "CTPS": "123", "RG": "456", "CPF": "529.982.247-26", "PIS": "12345678901",
    "Endereço": "Rua privada", "Bairro": "Centro", "Município": "Itaperuna", "CEP": "28300000",
    "UF": "RJ", "Permutado": "", "Permuta com": "", "Local da permuta": "", "Permuta desde": "", "Observações": "",
    ...overrides,
  };
  return DP_HEADERS.map((header) => values[header] ?? "");
}

describe("adaptador XLSX da planilha DP", () => {
  it("lê a aba e o leiaute real, normaliza datas e conserva matrícula", async () => {
    const rows = await parseDpStaffWorkbookAsync(await workbookBuffer([sourceRow()]));
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ matricula: "1540-7", nome: "João Exemplo", admissao: "2010-02-01", nascimento: "1980-03-10" });
  });

  it("preserva a linha física original quando há linhas vazias no XLSX", async () => {
    const workbook = new ExcelJS.Workbook();
    const sheet = workbook.addWorksheet(DP_SHEET);
    sheet.addRow([...DP_HEADERS]);
    sheet.addRow(sourceRow({ "Matrícula": "100-1" }));
    sheet.addRow([""]);
    sheet.addRow(sourceRow({ "Matrícula": "200-2" }));
    const output = await workbook.xlsx.writeBuffer();
    const bytes = new Uint8Array(output);
    const buffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
    const parsed = dpStaffRowsToParsed(await parseDpStaffWorkbookAsync(buffer));
    expect(parsed.map((row) => row.lineRef)).toEqual(["Servidores:2", "Servidores:4"]);
  });

  it("recusa cabeçalhos duplicados sem confundi-los com células vazias", async () => {
    const workbook = new ExcelJS.Workbook();
    const sheet = workbook.addWorksheet(DP_SHEET);
    const headers = [...DP_HEADERS];
    headers[1] = headers[0]!;
    sheet.addRow(headers);
    const buffer = await workbook.xlsx.writeBuffer();
    const bytes = new Uint8Array(buffer);
    await expect(parseDpStaffWorkbookAsync(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer))
      .rejects.toThrow("cabeçalhos duplicados");
  });

  it("recusa leiaute incompatível e matrícula duplicada", async () => {
    const bad = new ExcelJS.Workbook();
    bad.addWorksheet(DP_SHEET).addRow(["Nome", "Matrícula"]);
    const b = await bad.xlsx.writeBuffer();
    const bytes = new Uint8Array(b);
    await expect(parseDpStaffWorkbookAsync(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer)).rejects.toThrow("Colunas ausentes");

    const dup = await workbookBuffer([sourceRow(), sourceRow({ "Matrícula": "15407" })]);
    await expect(parseDpStaffWorkbookAsync(dup)).rejects.toThrow("Matrícula repetida");
  });

  it("não persiste CPF, PIS, contato ou endereço no staging genérico", async () => {
    const rows = await parseDpStaffWorkbookAsync(await workbookBuffer([sourceRow()]));
    const [parsed] = dpStaffRowsToParsed(rows);
    const serialized = JSON.stringify(parsed);
    expect(serialized).not.toContain("52998224726");
    expect(serialized).not.toContain("00000000000");
    expect(serialized).not.toContain("privado@example.test");
    expect(serialized).not.toContain("Rua privada");
    expect(parsed?.raw["cpf_status"]).toBe("invalido");
    expect(parsed?.raw["matricula_norm"]).toBe("15407");
  });

  it("reconhece matrículas distintas com o mesmo CPF e variação apenas de acento", async () => {
    const result = await analyzeDpStaffWorkbook(await workbookBuffer([
      sourceRow({ "Matrícula": "100-1", "CPF": "529.982.247-25", "Nome": "Joao Exemplo" }),
      sourceRow({ "Matrícula": "200-2", "CPF": "529.982.247-25", "Nome": "JOÃO EXEMPLO" }),
    ]));
    expect(result.repeatedCpfGroups).toBe(1);
    expect(result.repeatedCpfRows).toBe(2);
    expect(result.harmlessNameVariantGroups).toBe(1);
    expect(result.nameConflictGroups).toBe(0);
  });

  it("identifica candidato inequívoco de correção de DV sem expor o CPF", async () => {
    const result = await analyzeDpStaffWorkbook(await workbookBuffer([
      sourceRow({ "Matrícula": "100-1", "CPF": "529.982.247-25", "Nome": "Fulana Sintética", "PIS": "12345678901" }),
      sourceRow({ "Matrícula": "200-2", "CPF": "529.982.247-26", "Nome": "FULANA SINTÉTICA", "PIS": "12345678901" }),
    ]));
    expect(result.automaticDvCorrectionCandidates).toBe(1);
    expect(JSON.stringify(result)).not.toContain("52998224725");
  });

  it("preserva matrícula alfanumérica no staging e na chave de identidade", async () => {
    const rows = await parseDpStaffWorkbookAsync(await workbookBuffer([
      sourceRow({ "Matrícula": "SM-MT/001-A" }),
    ]));
    const [parsed] = dpStaffRowsToParsed(rows);
    expect(normalizeDpRegistration("SM-MT/001-A")).toBe("SM-MT/001-A");
    expect(normalizeDpRegistration("61.725-3")).toBe("617253");
    expect(parsed?.raw["matricula_norm"]).toBe("SM-MT/001-A");
  });

  it("não sugere correção automática de DV sem nascimento e PIS coincidentes", async () => {
    const result = await analyzeDpStaffWorkbook(await workbookBuffer([
      sourceRow({ "Matrícula": "100-1", "CPF": "529.982.247-25", "Nome": "Fulana Sintética" }),
      sourceRow({ "Matrícula": "200-2", "CPF": "529.982.247-26", "Nome": "FULANA SINTÉTICA", "PIS": "11111111111" }),
    ]));
    expect(result.automaticDvCorrectionCandidates).toBe(0);
  });
});
