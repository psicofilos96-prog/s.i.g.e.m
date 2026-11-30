import { createFileRoute, redirect } from "@tanstack/react-router";

/** Compatibilidade de URL antiga: DP é fonte externa, não módulo operacional do SIGEM. */
export const Route = createFileRoute("/departamento-pessoal")({
  beforeLoad: () => {
    throw redirect({ to: "/profissionais" });
  },
});
