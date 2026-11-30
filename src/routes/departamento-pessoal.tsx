import { createFileRoute, redirect } from "@tanstack/react-router";

/** Compatibilidade de URL antiga: o módulo DP não existe no SIGEM. */
export const Route = createFileRoute("/departamento-pessoal")({
  beforeLoad: () => {
    throw redirect({ to: "/profissionais" });
  },
});
