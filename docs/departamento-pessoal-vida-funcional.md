# Registros funcionais e identidade profissional no SIGEM

## Situação atual
- Classe: **Referência vigente**. Define as entidades e limites do domínio Profissionais; regras técnicas detalhadas prevalecem nos `AGENTS.md`.
- Atualização: decisão do proprietário de 2026-11-30; não existe módulo, login ou perfil operacional de DP.


## Decisão vigente

Não existe módulo, login ou perfil operacional de Departamento Pessoal no SIGEM. O Departamento Pessoal é uma fonte externa de planilhas. O Administrador importa os arquivos; a Secretaria Escolar e o CIECE mantêm diretamente as associações administrativas das pessoas às unidades, respeitando seus escopos.

A antiga rota `/departamento-pessoal` é apenas um redirecionamento de compatibilidade para `/profissionais`; não oferece uma estação de trabalho de DP.

## Entidades que permanecem no domínio Profissionais

| Entidade | Destino canônico |
|---|---|
| Pessoa | `institutional_persons` |
| Identificador civil | `institutional_person_identifiers` — CPF por HMAC |
| Vínculo funcional e matrícula | `professional_functional_links` |
| Lotação oficial | `professional_postings` |
| Exercício/função exercida | `professional_exercises` |
| Habilitação/especialidade | `professional_qualifications` |
| Evento funcional | `professional_functional_events` |
| Processo funcional | `professional_functional_processes` |
| Associação administrativa pessoa-unidade | `school_staff_person_link_events` |

Essas entidades não são intercambiáveis. A associação administrativa à escola não cria vínculo empregatício nem lotação oficial. Cada matrícula continua sendo um registro funcional independente, mesmo quando pertence à mesma pessoa.

## Governança e segurança

- Escritas funcionais e escolares são realizadas por operações autorizadas e auditadas do SIGEM.
- Secretaria Escolar atua somente na própria unidade.
- CIECE tem abrangência de rede no mecanismo de vinculação.
- O Administrador importa a fonte externa e administra a reconciliação; somente ele recebe `gerir-importacao-de-servidores-dp`.
- O DP não participa de fluxos internos de aprovação.
- Registros históricos são preservados; correções são novas versões ou eventos, não apagamentos silenciosos.
- Ausência em arquivo de origem não encerra vínculo automaticamente.

## Limites

Folha de pagamento, previdência, pensão e consignações permanecem fora do SIGEM. Catálogos e atos oficiais continuam sujeitos às regras de homologação aplicáveis; a importação não inventa cargos, funções ou lotações.
