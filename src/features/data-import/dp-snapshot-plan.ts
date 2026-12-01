import { normalizeDpRegistration } from "./dp-staff-workbook";

export type DpSnapshotComparable = Readonly<{
  registration: string;
  fullName: string;
  category: string | null;
  qpMec: string | null;
  cargo: string | null;
  functionName: string | null;
  workplace: string | null;
  employmentType: string | null;
  admissionDate: string | null;
}>;

export type DpSnapshotSourceRow = DpSnapshotComparable & Readonly<{ sourceLine: number }>;

export type DpSnapshotStatus =
  | "novo"
  | "inalterado"
  | "alterado"
  | "sem-matricula"
  | "duplicado-na-fonte"
  | "conflito-de-identidade";

export type DpSnapshotItem = Readonly<{
  registrationKey: string;
  sourceLine: number;
  status: DpSnapshotStatus;
  changedFields: readonly (keyof DpSnapshotComparable)[];
  /** Identificador do vínculo anterior, quando a matrícula já existe. */
  previousRef: string | null;
}>;

export type DpSnapshotPlan = Readonly<{
  items: readonly DpSnapshotItem[];
  counts: Readonly<Record<DpSnapshotStatus, number>>;
  /** Ausência não é desligamento. Itens ausentes ficam apenas como pendência de conferência. */
  absentFromSource: readonly Readonly<{ registrationKey: string; previousRef: string }>[];
}>;

const FIELDS: readonly (keyof DpSnapshotComparable)[] = [
  "fullName", "category", "qpMec", "cargo", "functionName", "workplace", "employmentType", "admissionDate",
];

const normalizeValue = (field: keyof DpSnapshotComparable, value: string | null): string | null => {
  if (value === null) return null;
  const normalized = value.normalize("NFKC").trim().replace(/\s+/g, " ");
  if (field === "fullName" || field === "workplace") {
    return normalized.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLocaleLowerCase("pt-BR");
  }
  return normalized.toLocaleLowerCase("pt-BR");
};

/**
 * Compara dois retratos administrativos sem escrever no cadastro.
 * A matrícula identifica o vínculo; a identidade da pessoa é reconciliada separadamente
 * por CPF-HMAC e conferência nominal. Ausência no arquivo nunca encerra um vínculo.
 */
export function buildDpSnapshotPlan(
  source: readonly DpSnapshotSourceRow[],
  previous: readonly (DpSnapshotComparable & Readonly<{ ref: string }> )[],
): DpSnapshotPlan {
  const previousByKey = new Map<string, Array<DpSnapshotComparable & { ref: string }>>();
  for (const row of previous) {
    const key = normalizeDpRegistration(row.registration);
    if (!key) continue;
    previousByKey.set(key, [...(previousByKey.get(key) ?? []), row]);
  }

  const sourceCounts = new Map<string, number>();
  for (const row of source) {
    const key = normalizeDpRegistration(row.registration);
    if (key) sourceCounts.set(key, (sourceCounts.get(key) ?? 0) + 1);
  }

  const items = source.map((row): DpSnapshotItem => {
    const key = normalizeDpRegistration(row.registration);
    if (!key) {
      return { registrationKey: "", sourceLine: row.sourceLine, status: "sem-matricula", changedFields: [], previousRef: null };
    }
    if ((sourceCounts.get(key) ?? 0) > 1) {
      return { registrationKey: key, sourceLine: row.sourceLine, status: "duplicado-na-fonte", changedFields: [], previousRef: null };
    }
    const matches = previousByKey.get(key) ?? [];
    if (matches.length > 1) {
      return { registrationKey: key, sourceLine: row.sourceLine, status: "conflito-de-identidade", changedFields: [], previousRef: null };
    }
    const old = matches[0];
    if (!old) {
      return { registrationKey: key, sourceLine: row.sourceLine, status: "novo", changedFields: [], previousRef: null };
    }
    const changedFields = FIELDS.filter((field) =>
      normalizeValue(field, row[field]) !== normalizeValue(field, old[field]),
    );
    return {
      registrationKey: key,
      sourceLine: row.sourceLine,
      status: changedFields.length ? "alterado" : "inalterado",
      changedFields,
      previousRef: old.ref,
    };
  });

  // Só uma ausência inequívoca no histórico pode virar pendência. Chaves duplicadas
  // no snapshot anterior são conflitos de dados e não devem gerar pendências repetidas.
  const absentFromSource = [...previousByKey.entries()].flatMap(([key, rows]) =>
    rows.length === 1 && !sourceCounts.has(key)
      ? [{ registrationKey: key, previousRef: rows[0]!.ref }]
      : [],
  );
  const counts: Record<DpSnapshotStatus, number> = {
    novo: 0, inalterado: 0, alterado: 0, "sem-matricula": 0,
    "duplicado-na-fonte": 0, "conflito-de-identidade": 0,
  };
  for (const item of items) counts[item.status]++;
  return { items, counts, absentFromSource };
}
