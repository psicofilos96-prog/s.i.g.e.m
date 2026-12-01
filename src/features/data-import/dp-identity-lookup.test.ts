import { describe, expect, it, vi } from "vitest";
import type { Rpc } from "./import-engine";
import { lookupDpIdentityByCpf } from "./dp-identity-lookup";

const rpcResult = (data: unknown, error: { message: string } | null = null): Rpc =>
  vi.fn(async () => ({ data, error })) as unknown as Rpc;

describe("cliente da RPC de identidade DP", () => {
  it("encaminha o CPF somente à RPC e devolve resultado sem identificador civil", async () => {
    const rpc = rpcResult([{ outcome: "encontrado", person_id: "person-1", display_name: "João da Silva" }]);
    const result = await lookupDpIdentityByCpf(7, "52998224725", rpc);
    expect(rpc).toHaveBeenCalledWith("dp_lookup_person_by_cpf", { _cpf: "52998224725" });
    expect(result).toEqual({
      sourceLine: 7, outcome: "encontrado", personId: "person-1", canonicalName: "João da Silva",
    });
    expect(JSON.stringify(result)).not.toMatch(/52998224725|cpf|pis/i);
  });

  it("preserva os resultados sem correspondência sem inventar pessoa", async () => {
    for (const outcome of ["nao-encontrado", "conflito", "entrada-invalida"] as const) {
      const rpc = rpcResult([{ outcome, person_id: null, display_name: null }]);
      await expect(lookupDpIdentityByCpf(2, "", rpc)).resolves.toMatchObject({
        sourceLine: 2, outcome, personId: null, canonicalName: null,
      });
    }
  });

  it("não faz chamadas automáticas adicionais quando o limite é atingido", async () => {
    const rpc = rpcResult(null, { message: "dp-lookup:rate-limited" });
    await expect(lookupDpIdentityByCpf(2, "52998224725", rpc)).rejects.toThrow("dp-lookup:rate-limited");
    expect(rpc).toHaveBeenCalledTimes(1);
  });

  it("normaliza erros de autorização e sessão sem expor mensagens do servidor", async () => {
    await expect(lookupDpIdentityByCpf(2, "52998224725", rpcResult(null, {
      message: "dp-lookup:capability-required CPF=52998224725",
    }))).rejects.toThrow("dp-lookup:capability-required");
    await expect(lookupDpIdentityByCpf(2, "52998224725", rpcResult(null, {
      message: "session:required",
    }))).rejects.toThrow("dp-lookup:session-required");
    await expect(lookupDpIdentityByCpf(2, "52998224725", rpcResult(null, {
      message: "unexpected database detail 52998224725",
    }))).rejects.toThrow("dp-lookup:request-failed");
  });

  it("rejeita linha inválida antes de consultar o servidor", async () => {
    const rpc = rpcResult([]);
    await expect(lookupDpIdentityByCpf(0, "52998224725", rpc)).rejects.toThrow("dp-identity:invalid-source-line");
    expect(rpc).not.toHaveBeenCalled();
  });

  it("rejeita respostas ausentes, múltiplas, incompletas ou com PII em campos inesperados", async () => {
    for (const data of [
      null,
      [],
      [{ outcome: "encontrado", person_id: null, display_name: "Maria" }],
      [{ outcome: "encontrado", person_id: "person-1", display_name: " " }],
      [{ outcome: "nao-encontrado", person_id: "person-1", display_name: null }],
      [
        { outcome: "nao-encontrado", person_id: null, display_name: null },
        { outcome: "nao-encontrado", person_id: null, display_name: null },
      ],
      [{ outcome: "desconhecido", person_id: null, display_name: null }],
    ]) {
      await expect(lookupDpIdentityByCpf(2, "52998224725", rpcResult(data))).rejects.toThrow("dp-lookup:invalid-response");
    }
  });
});
