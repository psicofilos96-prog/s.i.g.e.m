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
    if (!Number.isSafeInteger(row.sourceLine) || row.sourceLine < 1) {
      throw new Error("dp-identity:invalid-source-line");
    }
    if (typeof row.fullName !== "string") throw new Error("dp-identity:invalid-source-name");
    if (rowsByLine.has(row.sourceLine)) throw new Error("dp-identity:duplicate-source-line");
    rowsByLine.set(row.sourceLine, row);
  }

  const resultsByLine = new Map<number, DpCpfLookupResult>();
  for (const result of lookupResults) {
    if (!Number.isSafeInteger(result.sourceLine) || result.sourceLine < 1) {
      throw new Error("dp-identity:invalid-lookup-source-line");
    }
    if (!rowsByLine.has(result.sourceLine)) throw new Error("dp-identity:unknown-source-line");
    if (resultsByLine.has(result.sourceLine)) throw new Error("dp-identity:duplicate-lookup-result");
    if (!["encontrado", "nao-encontrado", "conflito", "entrada-invalida"].includes(result.outcome)) {
      throw new Error("dp-identity:invalid-lookup-outcome");
    }
    if (result.outcome === "encontrado") {
      if (typeof result.personId !== "string" || !result.personId.trim()
        || typeof result.canonicalName !== "string" || !result.canonicalName.trim()) {
        throw new Error("dp-identity:found-result-incomplete");
      }
    } else if (result.personId !== null || result.canonicalName !== null) {
      throw new Error("dp-identity:unexpected-identity-on-unmatched-result");
    }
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

    const normalizedSourceName = normalizeDpName(row.fullName);
    const normalizedCanonicalName = normalizeDpName(result.canonicalName!);
    // Dois nomes vazios nunca constituem evidência de identidade equivalente.
    const nameEquivalent = normalizedSourceName.length > 0
      && normalizedCanonicalName.length > 0
      && normalizedSourceName === normalizedCanonicalName;
    return {
      sourceLine: row.sourceLine,
      status: nameEquivalent ? "identidade-confirmada" : "conflito-nominal",
      personRef: result.personId!.trim(),
      nameEquivalent,
    };
  });
}
