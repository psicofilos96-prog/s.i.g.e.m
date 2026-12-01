import { normalizeDpName } from "./dp-staff-workbook";

/** Resultado efêmero de uma RPC segura. O CPF não faz parte deste contrato. */
export type DpCpfLookupResult = Readonly<{
  sourceLine: number;
  outcome: "encontrado" | "nao-encontrado" | "conflito" | "entrada-invalida";
  personId: string | null;
  canonicalName: string | null;
}>;

export type DpIdentityResolutionStatus =
  | "identidade-confirmada"
  | "identidade-nova"
  | "conflito-nominal"
  | "conflito-de-identidade"
  | "cpf-invalido";

export type DpIdentityResolution = Readonly<{
  sourceLine: number;
  status: DpIdentityResolutionStatus;
  personRef: string | null;
  /** Indica somente equivalência após normalização; não substitui conferência humana em divergências reais. */
  nameEquivalent: boolean | null;
}>;

/**
 * Associa resultados do lookup CPF-HMAC transitório às linhas do snapshot.
 * Não recebe nem devolve CPF, não persiste dados e não cria/atualiza pessoas ou vínculos.
 */
export function resolveDpIdentityResults(
  sourceRows: readonly Readonly<{ sourceLine: number; fullName: string }>[],
  lookupResults: readonly DpCpfLookupResult[],
): DpIdentityResolution[] {
  const rowsByLine = new Map<number, Readonly<{ sourceLine: number; fullName: string }>>();
  for (const row of sourceRows) {
    if (rowsByLine.has(row.sourceLine)) throw new Error("dp-identity:duplicate-source-line");
    rowsByLine.set(row.sourceLine, row);
  }
  const resultsByLine = new Map<number, DpCpfLookupResult>();
  for (const result of lookupResults) {
    if (!rowsByLine.has(result.sourceLine)) throw new Error("dp-identity:unknown-source-line");
    if (resultsByLine.has(result.sourceLine)) throw new Error("dp-identity:duplicate-lookup-result");
    resultsByLine.set(result.sourceLine, result);
  }
  if (resultsByLine.size !== rowsByLine.size) throw new Error("dp-identity:incomplete-lookup-results");

  return sourceRows.map((row) => {
    const result = resultsByLine.get(row.sourceLine)!;
    if (result.outcome === "entrada-invalida") {
      return { sourceLine: row.sourceLine, status: "cpf-invalido", personRef: null, nameEquivalent: null };
    }
    if (result.outcome === "conflito") {
      return { sourceLine: row.sourceLine, status: "conflito-de-identidade", personRef: null, nameEquivalent: null };
    }
    if (result.outcome === "nao-encontrado") {
      return { sourceLine: row.sourceLine, status: "identidade-nova", personRef: null, nameEquivalent: null };
    }
    if (!result.personId || !result.canonicalName?.trim()) {
      throw new Error("dp-identity:found-result-incomplete");
    }
    const nameEquivalent = normalizeDpName(row.fullName) === normalizeDpName(result.canonicalName);
    return {
      sourceLine: row.sourceLine,
      status: nameEquivalent ? "identidade-confirmada" : "conflito-nominal",
      personRef: result.personId,
      nameEquivalent,
    };
  });
}
