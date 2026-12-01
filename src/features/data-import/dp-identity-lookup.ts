import type { Rpc } from "./import-engine";
import type { DpCpfLookupResult } from "./dp-identity-reconciliation";

type LookupRow = Readonly<{
  outcome: unknown;
  person_id: unknown;
  display_name: unknown;
}>;

function lookupFailure(message: string): Error {
  if (message.includes("dp-lookup:rate-limited")) return new Error("dp-lookup:rate-limited");
  if (message.includes("dp-lookup:capability-required")) return new Error("dp-lookup:capability-required");
  if (message.includes("session:required")) return new Error("dp-lookup:session-required");
  return new Error("dp-lookup:request-failed");
}

/**
 * Consulta uma identidade por vez. O CPF é encaminhado somente como argumento
 * transitório da RPC; nunca é incluído no retorno, em logs ou em mensagens de erro.
 *
 * O limite do servidor é de 20 consultas por usuário em 10 minutos. Este helper
 * não tenta contornar o limite nem repete chamadas automaticamente.
 */
export async function lookupDpIdentityByCpf(
  sourceLine: number,
  cpf: string,
  rpc: Rpc,
): Promise<DpCpfLookupResult> {
  if (!Number.isSafeInteger(sourceLine) || sourceLine < 1) {
    throw new Error("dp-identity:invalid-source-line");
  }
  if (typeof cpf !== "string") throw new Error("dp-identity:invalid-cpf-input");

  const { data, error } = await rpc("dp_lookup_person_by_cpf", { _cpf: cpf });
  if (error) throw lookupFailure(error.message);

  const rows = Array.isArray(data) ? data : data == null ? [] : [data];
  if (rows.length !== 1 || typeof rows[0] !== "object" || rows[0] === null) {
    throw new Error("dp-lookup:invalid-response");
  }

  const row = rows[0] as LookupRow;
  const outcomes = ["encontrado", "nao-encontrado", "conflito", "entrada-invalida"] as const;
  if (!outcomes.includes(row.outcome as (typeof outcomes)[number])) {
    throw new Error("dp-lookup:invalid-response");
  }

  if (row.outcome === "encontrado") {
    if (typeof row.person_id !== "string" || !row.person_id.trim()
      || typeof row.display_name !== "string" || !row.display_name.trim()) {
      throw new Error("dp-lookup:invalid-response");
    }
    return {
      sourceLine,
      outcome: "encontrado",
      personId: row.person_id.trim(),
      canonicalName: row.display_name.trim(),
    };
  }

  if (row.person_id !== null || row.display_name !== null) {
    throw new Error("dp-lookup:invalid-response");
  }
  return {
    sourceLine,
    outcome: row.outcome as Exclude<DpCpfLookupResult["outcome"], "encontrado">,
    personId: null,
    canonicalName: null,
  };
}
