import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { DpIdentityReview } from "./dp-identity-review";
import type { StagedRow } from "./import-engine";

const mocks = vi.hoisted(() => ({
  parse: vi.fn(),
  lookup: vi.fn(),
}));

vi.mock("./dp-staff-workbook", () => ({ parseDpStaffWorkbookAsync: mocks.parse }));
vi.mock("./dp-identity-lookup", () => ({ lookupDpIdentityByCpf: mocks.lookup }));
vi.mock("./import-source", () => ({ importRpc: vi.fn() }));

const rows = [{
  line_ref: "Servidores:3",
  raw: { nome: "João Exemplo", cpf_status: "valido" },
  normalized: { nome: "João Exemplo", cpf_status: "valido" },
  identity_key: "matricula:1001",
  outcome: "valida",
  reasons: [],
}] as unknown as StagedRow[];

describe("conferência individual de identidade DP", () => {
  beforeEach(() => {
    mocks.parse.mockReset();
    mocks.lookup.mockReset();
  });

  it("não consulta automaticamente e nunca exibe o CPF", () => {
    render(<DpIdentityReview buffer={new ArrayBuffer(8)} rows={rows} onClose={vi.fn()} />);
    expect(mocks.parse).not.toHaveBeenCalled();
    expect(mocks.lookup).not.toHaveBeenCalled();
    expect(screen.queryByText("52998224725")).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Consultar identidade desta linha" })).toBeEnabled();
  });

  it("consulta somente a linha explicitamente selecionada e apresenta resultado sem CPF", async () => {
    mocks.parse.mockResolvedValue([{ sourceLine: 3, cpf: "52998224725", nome: "João Exemplo" }]);
    mocks.lookup.mockResolvedValue({
      sourceLine: 3, outcome: "encontrado", personId: "person-1", canonicalName: "JOAO EXEMPLO",
    });
    render(<DpIdentityReview buffer={new ArrayBuffer(8)} rows={rows} onClose={vi.fn()} />);
    fireEvent.click(screen.getByRole("button", { name: "Consultar identidade desta linha" }));
    await waitFor(() => expect(mocks.lookup).toHaveBeenCalledTimes(1));
    expect(mocks.lookup).toHaveBeenCalledWith(3, "52998224725", expect.anything());
    expect(await screen.findByText(/nome equivalente após normalização/i)).toBeInTheDocument();
    expect(screen.queryByText("52998224725")).not.toBeInTheDocument();
  });

  it("trata rate limit sem repetir chamada", async () => {
    mocks.parse.mockResolvedValue([{ sourceLine: 3, cpf: "52998224725", nome: "João Exemplo" }]);
    mocks.lookup.mockRejectedValue(new Error("dp-lookup:rate-limited"));
    render(<DpIdentityReview buffer={new ArrayBuffer(8)} rows={rows} onClose={vi.fn()} />);
    fireEvent.click(screen.getByRole("button", { name: "Consultar identidade desta linha" }));
    expect(await screen.findByText(/Limite de consultas atingido/i)).toBeInTheDocument();
    expect(mocks.lookup).toHaveBeenCalledTimes(1);
  });
});
