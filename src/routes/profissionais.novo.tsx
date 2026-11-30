import { createFileRoute } from "@tanstack/react-router";
import { brand } from "@/config/branding";
import { SchoolStaffRegistrationPage } from "@/features/professionals/school-staff-registration-page";
export const Route=createFileRoute("/profissionais/novo")({head:()=>({meta:[{title:`Cadastrar servidor — ${brand.name}`},{name:"description",content:"Localização por CPF e solicitação de vinculação à unidade escolar."}]}),component:SchoolStaffRegistrationPage});
