# Integração com o Departamento Pessoal — fonte externa

## Situação atual
- Classe: **Referência vigente**. Descreve a fronteira de integração em vigor; regras técnicas detalhadas prevalecem nos `AGENTS.md`.
- Atualização: decisão do proprietário de 2026-11-30; o DP é exclusivamente fonte externa de planilhas.


## Decisão vigente

O Departamento Pessoal **não é um módulo do SIGEM**. Não existe login, perfil operacional, estação de trabalho ou fila de aprovação do DP dentro do sistema.

O DP é exclusivamente a origem externa de planilhas periódicas de servidores. O SIGEM recebe esses arquivos por meio do ambiente de importação do Administrador.

## Responsabilidades

| Agente | Responsabilidade no SIGEM |
|---|---|
| Departamento Pessoal externo | Produzir e fornecer a planilha de origem. Não acessa o SIGEM. |
| Administrador do SIGEM | Enviar a planilha, conferir a prévia, validar a importação e acompanhar a reconciliação. |
| Secretaria Escolar | Vincular diretamente pessoas à própria unidade escolar, dentro das permissões da escola. |
| CIECE | Utilizar o mesmo mecanismo de vinculação com abrangência de toda a rede municipal. |
| SIGEM | Validar identidade, preservar matrículas distintas, manter histórico, auditoria e regras de autorização. |

Não existe etapa de encaminhamento, aprovação, atendimento ou recusa pelo DP.

## Regras de integridade

- A ausência de uma matrícula em um arquivo não significa desligamento.
- Uma pessoa pode possuir várias matrículas; a identidade é única, mas os registros funcionais permanecem independentes.
- CPF é validado por módulo 11 e comparado por HMAC; não é armazenado em texto aberto no staging genérico.
- Correção automática de dígitos verificadores exige coincidência da base de nove dígitos, nome normalizado e corroboradores independentes sem divergência. Casos insuficientes ficam para validação.
- Lotação textual da planilha não é convertida automaticamente em escola. A correspondência exige reconciliação explícita.
- A importação altera somente dados cuja origem é o arquivo do DP; não sobrescreve vínculos escolares, permissões, atribuições ou auditoria gerenciada pelo SIGEM.

## Distinção dos registros

Pessoa, matrícula/registro funcional, associação administrativa à unidade, lotação oficial, exercício e atribuição docente são entidades distintas. Vincular uma pessoa à escola não cria, por si só, vínculo empregatício, lotação oficial, cargo, exercício ou regência.

## GPE

Não há contrato institucional de integração GPE. O leiaute permanece indisponível e nenhum arquivo é presumido.

## Fronteira de permissões

A migração 0638 cria a versão 9 da política: a Administração recebe `gerir-importacao-de-dados` e a capacidade específica `gerir-importacao-de-servidores-dp`, ambas em escopo de rede. CIECE conserva a importação genérica de outras fontes, mas não recebe a capacidade específica para carregar, listar, consultar ou registrar eventos da planilha DP; a interface também oculta esse adaptador. O backend reforça a restrição nas RPCs de staging, listagem, detalhe e eventos (migração 0639). CIECE recebe localização e associação pessoa-unidade em escopo de rede; a Secretaria conserva o mesmo mecanismo no escopo da própria escola. A política vigente deixa de conceder capacidades ao tipo legado `rh-profissionais-da-rede`, e a migração 0637 impede novas atuações desse tipo. A aplicação no banco depende da implantação ordenada das migrações.
