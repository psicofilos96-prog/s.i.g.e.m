import { DemoOnlyRoute } from "@/features/classes/demo-only-route";
import { Outlet, createFileRoute, useRouterState } from "@tanstack/react-router";

export const Route = createFileRoute("/profissionais")({ component: ProfessionalsLayout });
function ProfessionalsLayout() {
  const path = useRouterState({ select: (r) => r.location.pathname });
  if (/^\\/profissionais\\/novo\\/?$/.test(path) || /^\\/profissionais\\/?$/.test(path)) return <Outlet />;
  return <DemoOnlyRoute what="Esta consulta detalhada ainda usa dados demonstrativos." real="/departamento-pessoal" realLabel="Abrir a vida funcional (DP)">{() => <Outlet />}</DemoOnlyRoute>;
}
