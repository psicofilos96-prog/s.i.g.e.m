import { useEffect, useState } from "react";
import { Link } from "@tanstack/react-router";
import { CheckCircle2, Search, ShieldCheck, UserPlus } from "lucide-react";
import { OperationalPageHeader } from "@/components/sigem/operational";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { supabase } from "@/integrations/supabase/client";
import { useOwnSchoolId } from "@/features/authority/own-school";
import { isValidCpf } from "@/lib/cpf";

type Lookup = {
  outcome: "encontrado" | "nao-encontrado" | "conflito" | "entrada-invalida";
  person_id: string | null;
  display_name: string | null;
  functional_link_logical_ids: string[] | null;
};
type LinkResult = {
  event_id: string;
  person_id: string;
  display_name: string;
  person_reused: boolean;
  link_version: number;
  link_active: boolean;
};
type SchoolOption = { school_id: string; official_name: string; version_number: number; active: boolean };
type Rpc = (name: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: { message: string } | null }>;

export function SchoolStaffRegistrationPage() {
  const ownSchool = useOwnSchoolId();
  const [selectedSchool, setSelectedSchool] = useState("");
  const [schools, setSchools] = useState<SchoolOption[]>([]);
  const [cpf, setCpf] = useState("");
  const [name, setName] = useState("");
  const [lookup, setLookup] = useState<Lookup | null>(null);
  const [linked, setLinked] = useState<LinkResult | null>(null);
  const [busy, setBusy] = useState(false);
  const [loadingSchools, setLoadingSchools] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const digits = cpf.replace(/\D/g, "");
  const rpc: Rpc = (fn, args) => (supabase.rpc as unknown as Rpc)(fn, args);
  const schoolId = ownSchool || selectedSchool;
  const schoolLabel = ownSchool
    ? "sua unidade escolar"
    : schools.find((school) => school.school_id === selectedSchool)?.official_name ?? "unidade selecionada";

  useEffect(() => {
    if (ownSchool) {
      setSelectedSchool(ownSchool);
      return;
    }
    let cancelled = false;
    setLoadingSchools(true);
    void (async () => {
      try {
        const db = supabase as unknown as { from: (table: string) => any };
        const { data, error: queryError } = await db.from("institutional_school_record_versions")
          .select("school_id,official_name,version_number,active")
          .order("version_number", { ascending: false });
        if (queryError) throw queryError;
        const latest = new Map<string, SchoolOption>();
        for (const row of (data ?? []) as SchoolOption[]) {
          if (!latest.has(row.school_id)) latest.set(row.school_id, row);
        }
        if (!cancelled) setSchools([...latest.values()].filter((school) => school.active));
      } catch (cause) {
        if (!cancelled) setError(cause instanceof Error ? cause.message : "Não foi possível carregar as unidades.");
      } finally {
        if (!cancelled) setLoadingSchools(false);
      }
    })();
    return () => { cancelled = true; };
  }, [ownSchool]);

  const search = async () => {
    setBusy(true);
    setError(null);
    setLinked(null);
    setLookup(null);
    try {
      if (!schoolId) throw new Error("Selecione a unidade escolar.");
      if (!isValidCpf(digits)) throw new Error("CPF inválido. Confira os números digitados.");
      const { data, error: rpcError } = await rpc("locate_professional_exact", {
        _school: schoolId, _kind: "cpf", _value: digits,
      });
      if (rpcError) throw rpcError;
      const row = (Array.isArray(data) ? data[0] : null) as Lookup | null;
      if (!row) throw new Error("Consulta sem resultado.");
      setLookup(row);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Falha ao consultar CPF.");
    } finally {
      setBusy(false);
    }
  };

  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      if (!schoolId || !lookup || !["encontrado", "nao-encontrado"].includes(lookup.outcome)) {
        throw new Error("Consulte um CPF válido antes de continuar.");
      }
      if (lookup.outcome === "nao-encontrado" && !name.trim()) {
        throw new Error("Informe o nome completo.");
      }
      const { data, error: rpcError } = await rpc("record_school_staff_person_link", {
        _school: schoolId, _cpf: digits, _display_name: name.trim() || lookup.display_name || "", _active: true,
      });
      if (rpcError) throw rpcError;
      const row = (Array.isArray(data) ? data[0] : null) as LinkResult | null;
      if (!row) throw new Error("O SIGEM não confirmou a associação.");
      setLinked(row);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Falha ao associar servidor à unidade.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="space-y-5">
      <OperationalPageHeader
        title="Vincular servidor à unidade"
        description="Localize a pessoa pelo CPF e registre diretamente sua associação administrativa à unidade, sem fila de aprovação externa."
        parent={{ label: "Profissionais", to: "/profissionais" }}
      />
      <section className="max-w-2xl space-y-4 rounded-xl border bg-card p-5">
        {!ownSchool && (
          <div className="space-y-1">
            <Label htmlFor="staff-school">Unidade escolar</Label>
            <select
              id="staff-school"
              className="flex h-10 w-full rounded-md border border-input bg-background px-3 py-2 text-sm"
              value={selectedSchool}
              onChange={(event) => {
                setSelectedSchool(event.target.value);
                setLookup(null);
                setLinked(null);
              }}
              disabled={busy || loadingSchools}
            >
              <option value="">{loadingSchools ? "Carregando unidades…" : "Selecione uma unidade"}</option>
              {schools.map((school) => (
                <option key={school.school_id} value={school.school_id}>{school.official_name}</option>
              ))}
            </select>
          </div>
        )}
        {ownSchool && <p className="text-sm text-muted-foreground">Unidade: <strong>{schoolLabel}</strong></p>}
        <div className="space-y-1">
          <Label htmlFor="staff-cpf">CPF do servidor</Label>
          <Input
            id="staff-cpf"
            inputMode="numeric"
            autoComplete="off"
            value={cpf}
            onChange={(event) => {
              setCpf(event.target.value);
              setLookup(null);
              setLinked(null);
            }}
            placeholder="000.000.000-00"
            maxLength={14}
          />
        </div>
        <Button onClick={() => void search()} disabled={busy || !schoolId || digits.length !== 11}>
          <Search className="mr-2 size-4" />Consultar CPF
        </Button>

        {lookup && (
          <div className="space-y-3 rounded-lg border p-4" role="status">
            {lookup.outcome === "encontrado" ? (
              <>
                <p className="font-medium text-success"><CheckCircle2 className="mr-2 inline size-4" />Pessoa encontrada</p>
                <p className="text-sm">Nome cadastrado: <strong>{lookup.display_name}</strong></p>
                <p className="text-xs text-muted-foreground">A identidade existente será reutilizada.</p>
              </>
            ) : lookup.outcome === "nao-encontrado" ? (
              <>
                <p className="font-medium">CPF ainda não localizado no cadastro de pessoas</p>
                <p className="text-sm text-muted-foreground">Informe o nome para criar a identidade e associá-la à unidade.</p>
                <div className="space-y-1">
                  <Label htmlFor="staff-name">Nome completo</Label>
                  <Input id="staff-name" value={name} onChange={(event) => setName(event.target.value)} />
                </div>
              </>
            ) : (
              <p className="text-sm text-destructive">
                {lookup.outcome === "conflito" ? "CPF associado a identidades conflitantes. Operação bloqueada." : "CPF inválido."}
              </p>
            )}
            {["encontrado", "nao-encontrado"].includes(lookup.outcome) && (
              <Button onClick={() => void submit()} disabled={busy || (lookup.outcome === "nao-encontrado" && !name.trim())}>
                <UserPlus className="mr-2 size-4" />Vincular à unidade
              </Button>
            )}
          </div>
        )}

        {linked && (
          <div className="rounded-lg border p-4 text-sm" role="status">
            <p className="font-semibold"><CheckCircle2 className="mr-2 inline size-4" />Servidor associado à unidade</p>
            <p className="mt-1">{linked.display_name} — {schoolLabel}</p>
            <p className="mt-2 text-xs">Identidade {linked.person_reused ? "existente reutilizada" : "nova criada"} · versão da associação {linked.link_version}.</p>
            <p className="mt-1 text-xs">O evento foi registrado. Matrículas, cargos, contratos, lotações funcionais e permissões permanecem independentes.</p>
          </div>
        )}
        {error && <p role="alert" className="text-sm text-destructive">{error}</p>}
      </section>
      <div className="flex max-w-2xl items-start gap-3 rounded-lg bg-muted/50 p-4 text-sm">
        <ShieldCheck className="mt-0.5 size-5 shrink-0" />
        <p>O CPF é validado pelo módulo 11 no cliente e no servidor, e comparado por HMAC. O número não é gravado em texto aberto. A Secretaria atua na própria unidade; CIECE e Administração podem selecionar unidades da rede. Essa associação não altera o vínculo funcional.</p>
      </div>
      <Button asChild variant="outline"><Link to="/profissionais">Voltar</Link></Button>
    </div>
  );
}
