import { useMemo, useState } from "react";
import { Button } from "@/components/ui/button";
import type { StagedRow } from "./import-engine";
import { importRpc } from "./import-source";
import { lookupDpIdentityByCpf } from "./dp-identity-lookup";
import { resolveDpIdentityResults } from "./dp-identity-reconciliation";
import { parseDpStaffWorkbookAsync } from "./dp-staff-workbook";

type Props = Readonly<{
  buffer: ArrayBuffer;
  rows: readonly StagedRow[];
  onClose: () => void;
}>;

type ReviewResult = Readonly<{
  line: number;
  status: string;
  canonicalName: string | null;
}>;

const STATUS_LABEL: Record<string, string> = {
  "identidade-confirmada": "CPF localizado; nome equivalente após normalização.",
  "conflito-nominal": "CPF localizado, mas o nome diverge. Exige conferência humana.",
  "identidade-nova": "CPF válido não localizado. Isso não autoriza criar pessoa.",
  "conflito-de-identidade": "A consulta retornou conflito de identidade. Não prossiga automaticamente.",
  "cpf-invalido": "CPF inválido para consulta.",
};

export function DpIdentityReview({ buffer, rows, onClose }: Props) {
  const eligibleRows = useMemo(() => rows.flatMap((row) => {
    const match = /^Servidores:(\d+)$/.exec(row.line_ref);
    if (!match) return [];
    return [{
      line: Number(match[1]),
      name: String(row.normalized?.["nome"] ?? row.raw["nome"] ?? "Nome não disponível"),
      cpfStatus: String(row.normalized?.["cpf_status"] ?? row.raw["cpf_status"] ?? "desconhecido"),
    }];
  }), [rows]);
  const consultableRows = eligibleRows.filter((row) => row.cpfStatus === "valido");
  const [selectedLine, setSelectedLine] = useState<number>(() => consultableRows[0]?.line ?? 0);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [review, setReview] = useState<ReviewResult | null>(null);

  const selected = consultableRows.find((row) => row.line === selectedLine);

  async function consult() {
    if (!selected) return;
    setBusy(true);
    setMessage(null);
    setReview(null);
    let transientCpf: string | null = null;
    try {
      // Reabre o arquivo somente após ação explícita do operador. O CPF não é exibido,
      // armazenado em estado React, enviado a logs ou incluído no resultado da tela.
      transientCpf = (await parseDpStaffWorkbookAsync(buffer))
        .find((row) => row.sourceLine === selected.line)?.cpf ?? null;
      if (!transientCpf) {
        setMessage("A linha selecionada não contém CPF disponível. Nenhuma consulta foi realizada.");
        return;
      }
      const lookup = await lookupDpIdentityByCpf(selected.line, transientCpf, importRpc);
      const [resolved] = resolveDpIdentityResults(
        [{ sourceLine: selected.line, fullName: selected.name }],
        [lookup],
      );
      if (!resolved) throw new Error("dp-identity:invalid-response");
      setReview({
        line: selected.line,
        status: resolved.status,
        canonicalName: lookup.outcome === "encontrado" ? lookup.canonicalName : null,
      });
    } catch (error) {
      const code = error instanceof Error ? error.message : "";
      const safeMessages: Record<string, string> = {
        "dp-lookup:rate-limited": "Limite de consultas atingido. Aguarde a janela de 10 minutos; não repita nem automatize a consulta.",
        "dp-lookup:capability-required": "Sua sessão não possui a autorização necessária para consultar identidades do DP.",
        "dp-lookup:session-required": "Sua sessão expirou. Entre novamente para continuar.",
        "dp-lookup:request-failed": "Não foi possível concluir a consulta. Nenhum dado foi alterado.",
        "dp-lookup:invalid-response": "A resposta do serviço não pôde ser validada. Nenhum dado foi alterado.",
      };
      setMessage(safeMessages[code] ?? "Não foi possível consultar esta linha. Nenhum dado foi alterado.");
    } finally {
      // Solta a referência local ao identificador civil assim que a chamada termina.
      transientCpf = null;
      setBusy(false);
    }
  }

  return (
    <section className="space-y-3 rounded-lg border border-primary/30 bg-muted/20 p-4" aria-labelledby="dp-identity-review-title">
      <p className="text-sm text-muted-foreground">A comparação do nome equivalente após normalização é apenas um indício; divergências reais exigem conferência humana.</p>
      <div className="space-y-1">
        <h3 id="dp-identity-review-title" className="font-semibold">Conferência individual de identidade — DP</h3>
        <p className="text-sm text-muted-foreground">
          Escolha uma linha e solicite uma única consulta. Nenhuma consulta é automática; o CPF não aparece na tela nem é guardado no lote.
          O servidor limita cada usuário a 20 consultas em 10 minutos.
        </p>
      </div>
      {consultableRows.length === 0 ? (
        <p className="text-sm">Não há linhas com CPF válido disponíveis para consulta individual.</p>
      ) : (
        <>
          <label className="block text-sm">
            Linha da planilha
            <select
              className="mt-1 block w-full rounded border bg-background p-2"
              value={selectedLine || ""}
              disabled={busy}
              onChange={(event) => { setSelectedLine(Number(event.target.value)); setReview(null); setMessage(null); }}
            >
              {consultableRows.map((row) => (
                <option key={row.line} value={row.line}>Linha {row.line} — {row.name}</option>
              ))}
            </select>
          </label>
          <div className="flex flex-wrap gap-2">
            <Button onClick={() => void consult()} disabled={!selected || busy}>
              {busy ? "Consultando…" : "Consultar identidade desta linha"}
            </Button>
          </div>
        </>
      )}
      {message && <p role="status" className="text-sm">{message}</p>}
      {review && (
        <div className="rounded-md border bg-background p-3 space-y-1" role="status">
          <p className="text-sm font-medium">Resultado da linha {review.line}</p>
          <p className="text-sm">{STATUS_LABEL[review.status] ?? "Resultado exige revisão."}</p>
          {review.canonicalName && <p className="text-sm">Nome canônico: <strong>{review.canonicalName}</strong></p>}
          <p className="text-xs text-muted-foreground">
            Resultado apenas consultivo. A consulta não confirma vínculo, não cria pessoa e não altera o cadastro. A decisão final permanece com o operador autorizado.
          </p>
        </div>
      )}
      <div className="border-t pt-3">
        <Button size="sm" variant="outline" onClick={onClose} disabled={busy}>
          Encerrar conferência e liberar o arquivo da memória desta tela
        </Button>
      </div>
    </section>
  );
}
