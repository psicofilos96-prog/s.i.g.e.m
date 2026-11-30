# Associação de servidores às unidades escolares

## Autoridade e limites

O Departamento Pessoal é **fonte externa**. Não existe módulo operacional, login, fila de aprovação ou perfil DP no SIGEM. A Administração Geral importa a planilha oficial; o SIGEM conserva a proveniência e executa reconciliação segura.

A associação administrativa pessoa↔unidade é um domínio separado do vínculo funcional:

| Domínio | Entidade | Quem atua |
|---|---|---|
| Identidade civil | `institutional_persons` + `institutional_person_identifiers` (CPF-HMAC) | Administração/importação governada; associação pode localizar ou criar identidade mínima |
| Associação pessoa↔unidade | `school_staff_person_link_events` | Secretaria na própria escola; CIECE e Administração na rede |
| Vínculo funcional (matrícula, contrato, cargo) | `professional_functional_links` | Somente writers funcionais de rede explicitamente autorizados |
| Lotação funcional oficial | `professional_postings` / presença escolar | Writers próprios e competências correspondentes |
| Regência | `teaching_assignment*` | Fluxo pedagógico próprio |

A associação de pessoa à unidade não cria contrato, matrícula funcional, cargo, lotação oficial, exercício, regência ou permissão de acesso. Cada associação é um evento append-only, com autoria, sequência e reversão por novo evento.

## Permissões

- **Secretaria Escolar:** associa servidores exclusivamente à sua unidade, validada no banco.
- **CIECE:** consulta e associa servidores em qualquer unidade da rede, com competência de alcance de rede.
- **Administração Geral:** administra associações em toda a rede e é a única autoridade com acesso à Central de Importações para carregar planilhas do DP.
- **DP:** não aprova, não recebe solicitações e não possui conta operacional no SIGEM.

## Identificação e proteção

- CPF é validado por módulo 11 no cliente e no banco.
- A busca exata compara HMAC; CPF em texto aberto não é armazenado em eventos nem em staging genérico.
- CPF associado a mais de uma identidade é conflito bloqueante; nunca se fundem pessoas automaticamente.
- Um CPF já cadastrado reutiliza a pessoa canônica; diferenças de acentuação/caixa no nome não criam nova identidade.
- A associação não altera dados funcionais importados nem as decisões e auditorias geridas pelo SIGEM.

## Situação de implantação

A migration 0637 cria o ledger de associação direta e a política de capacidades v9. Ela ainda depende da execução e homologação no ambiente Cloud. A importação transacional completa do snapshot DP e a reconciliação persistente de divergências de identidade são etapas separadas e ainda não são declaradas concluídas.
