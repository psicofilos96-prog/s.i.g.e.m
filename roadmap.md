# Roadmap — SIGEM simples no design original

## Pós-merge da PR #39 — importação DP governada (01/12/2026)
- [x] Reconciliar 0635/0636: arquivos, journal, timestamps e hashes coincidem; 0636 não foi reaplicada.
- [ ] BLOQUEADO antes de 0637–0640 (causa raiz confirmada 01/12): na v9 montada pela 0638, `gerir-importacao-de-dados` só tem regra da Administração Geral (v8 tem 0 regras dela) e não está em `sigem_master_reserved_capabilities` → `master-only-capability`. A 0638 também omitia `manter-registro-funcional` (coberta pela linha provisória, que é necessária, não resíduo). Correção: reservar ambas dentro da própria 0638 (`ON CONFLICT DO NOTHING`) e atualizar o hash congelado; a edição de `drizzle/` é bloqueada ao agente, então aguarda PR do proprietário ou autorização explícita para registrar a reserva por outro caminho. Depois: rodar o runner nativo para 0637–0640 e só então writer DP, reconciliação HMAC, divergências auditáveis e integração do importador.
- [ ] A reconciliação provisória `sigem_master_reserved_capabilities/manter-registro-funcional` (decisão 2026-12-01) permanece porque o catálogo é append-only e recusou sua remoção; não altera o acesso efetivo da política v8.
- [ ] Writer transacional DP, identidade por HMAC, divergências auditáveis e integração da Administração aguardam a reconciliação do runner, conforme a dependência explicitada pelo proprietário.
- [ ] Testes SQL/focais/gerais da implementação DP não foram iniciados porque a etapa obrigatória de migrations não foi concluída. Sem branch/PR, dados reais de servidores ou publicação.
- [x] Corrigir o erro preexistente de tipagem no Mapa sem mudança de comportamento: build automático OK em 01/12 11:22:57 UTC e 178 testes focais PASS; lint do arquivo conserva 30 erros antigos de `any`, nenhum introduzido nesta rodada.

## Limpeza restrita da escola de teste (27/11/2026)
- [x] Excluir integralmente inep-99999901 e fatos exclusivamente fictícios: operação `48bd1c11-fcd7-4b7c-ae2f-52034c9384d0` (migration 0634) removeu 1.828 linhas em 70 tabelas; auditoria arquivada integralmente no registro da operação.
- [x] Provar as 80 matrículas sem operação: 56 "Escola de teste movida para 2027" + 24 registradas pela conta da secretaria de teste, que nunca matriculou em outra escola.
- [x] Conferir zero resíduos/órfãos: varredura textual e por IDs em todas as tabelas públicas; restam só o registro técnico e 3 eventos de senha das contas de teste (contas de login continuam existindo). 55 escolas e fontes reais 1.797/219 com hashes idênticos.
- [ ] Contas de login de teste (sec./diresc./orientaped.99999901, prof.teste1-3) seguem existindo sem vínculo: remoção depende de decisão do proprietário.

## Apresentação dos fluxos escolares (23/11/2026)
- [x] Padronizar Movimentações (tabela/tipo/status/menu/nomes), Enturmações (dois atalhos), Vagas (ausência explícita/atalho ao fluxo de capacidade) e Fila (cards/menu de cinco transições); convocação mantida recolhida, matrícula só abre o fluxo existente.
- [x] 96 testes focais PASS (21 novos de interação), lint focal exit 0; typecheck/build automáticos OK em 23/11 às 13:31:18 UTC após corrigir erro no teste; verify acessibilidade (9 testes), migrations e diff PASS. Nenhuma regra/migration/dado alterado ou publicação.
- [ ] Revisão autenticada das três listas e pré-seleção real da capacidade bloqueadas: solicitante sem conta correspondente e emissão para sec.99999901 exige aprovação indisponível neste contexto. Enturmações conferida visualmente em 1280×1800 e 390×844; quatro rotas sem overflow/erros nos estados acessíveis sem sessão. Testes de interação simulados não provam RLS nem aceitação autenticada.

## Imagens ao registrar visita (21/11/2026)
- [x] Selecionar e pré-visualizar várias imagens no formulário das duas servidoras, reutilizando os anexos privados existentes; recuperação de envio mantém visita salva e chaves dos anexos.
- [x] 53 testes PASS, incluindo os dois perfis simulados e recuperação sem duplicação; lint limpo, build automático OK, integridade/acessibilidade/segurança PASS. Verificação de segredos acusa textos em dependências compiladas da .oj-cache, não nos arquivos alterados.
- [ ] Aceitação de envio real bloqueada: sessão autorizada de acomp1 abre aviso para sair e entrar novamente, sem liberar o módulo. Não foi gravada visita fictícia nem alterada qualquer permissão; depende de sessão interativa válida.

## Acompanhamento — escopo e assinaturas (16/11/2026)
- [x] Retirar conveniadas dos postos de Acompanhamento, preservando cadastros: 0632 aplicada; função executada em PostgreSQL descartável permite municipal urbana/rural e recusa conveniada urbana/rural e escola desconhecida. Não equivale a aceite com sessão real.
- [x] Acrescentar áreas de assinatura de responsáveis declarados, autoria registrada e uma assinatura adicional no PDF/Word; ambos inspecionados com entrada sintética sem gravar dados.
- [x] Reorganizar Acompanhamento em Visão Geral, Quadro de Providências e Detalhes; retirar passos e recolher responsáveis em diálogo.
- [x] Unificar exportações em menu, refinar badges/coluna de ação e visitas em grid com ícones; proteções de edição e cancelamento preservadas nas regressões.
- [x] Modernizar PDF de panorama/ficha/visita: sans-serif, cabeçalho/metadados, blocos e tabela de medidas, notas discretas e tabela zebradas. Inspeção encontrou cabeçalho de tabela órfão, logos ausentes na continuação e página extra só de rodapé; corrigidos e páginas finais reinspecionadas.
- [x] Trocar texto confuso da barra superior por Rede Municipal de Ensino sem alterar a autorização.
- [x] 204 testes focais PASS, lint sem erros, build automático OK; verificações de migrations/acessibilidade/segurança/segredos/rotas PASS. Sem publicação.
- [ ] Aceitação visual autenticada em computador/celular e leitura real positiva das 3 contas: bloqueada porque sessão mintada não contém session_id exigido pelo posto e as credenciais temporárias tentadas não conferem. Nenhuma conta, sessão oficial, capacidade ou regra de segurança alterada para contornar o bloqueio.

## Mapa Estatístico — clareza visual (16/11/2026)
- [x] Compactar topo em barra única com ajuda discreta, mês/ano/capa/PDF, sem banners ou escola repetida.
- [x] Resumos II/III derivados das células exibidas; tabela com extremos fixos e alerta de modalidade com acesso ao cadastro.
- [x] Acabamento I/IV/V/VI: identificação estruturada, edição autorizada, badges de movimentos e estados vazios limpos.
- [x] VII Conferência e envio com checklist dos campos exibidos, status canônico destacado e ação de envio; competência não aberta mantém envio desabilitado e explica o próximo passo.
- [x] 44 testes PASS e lint sem erros; Secretaria consultou todas as abas, PDF baixado e inspecionado, Total fixo medido dentro da tabela; computador/celular sem overflow ou erros. Novembro/2026 tem campos e consultas pendentes: não foi aberto/enviado/aprovado; nenhuma gravação ou publicação.

## Clareza e atendimento escolar (16/11/2026)
- [x] Limpar linguagem e estados de Secretaria/Gestão Escolar sem alterar permissões ou números; ajuda discreta e blocos negados ocultos.
- [x] Compactar início da Secretaria: busca, pendências clicáveis, ações agrupadas e movimentos em modais.
- [x] Atualizar tipografia/superfícies globais e corrigir colisão/duplicidade no menu e cabeçalho.
- [x] Melhorar rascunhos da matrícula e checklist recolhível com requisitos existentes.
- [x] 329 testes focais PASS; conta sec.99999901 abriu Secretaria/Gestão, buscou alunos reais de teste, alternou abas e abriu transferência em modal; rascunhos/checklist conferidos. Computador/celular sem overflow nem erros de execução. Sem gravação ou publicação.

## Simplificação completa do Diário do Professor (11/11/2026)
- [x] Minhas aulas com entrada direta após login, menu de seis entradas sem duplicação no desktop, chamadas/registro/turmas no workspace canônico; nomes lidos do cadastro e catálogo, sem IDs na apresentação.
- [x] Criação de avaliação e Pauta existentes integradas na tela Notas para contextos aptos; planejamento com foco no texto e opções recolhidas. Nenhuma regra, permissão ou dado oficial alterado.
- [x] Conta prof.teste1: entrada → Diário confirmada, sete disciplinas com nome/turma, formulário de aula e planejamento abertos; celular sem overflow. Envio fictício de aula recusado, texto preservado; não houve registro nem chamada. Regressões focais PASS.
- [x] Aceitação com prof.teste1 executada: corrigido RPC de leitura de aulas sem receiver do cliente, leitura vazia confirmada no navegador; 23 testes de paginação/harness PASS. Organização e período exclusivamente fictícios de fevereiro–novembro 2026 criados como admin e ligados às turmas 10/20/30, com autorização do proprietário registrada, sem norma oficial fabricada.
- [ ] Gravação de aula/chamada/notas não concluída: writer recusa calendário oficial ausente em 2026; nenhuma aula/chamada gravada. Notas abrem períodos e formulário, mas banco tem zero configurações avaliativas para 2026; nenhum resultado gravado. Calendário/norma de 2026 precisam de fonte e configuração institucionais próprias; não copiar 2027 nem inventar homologações. Formulário explica ausência da configuração; data de consulta acompanha Notas.

## Exercício operacional da escola de teste — 2026 (09/11/2026)
- [x] Conta real da Secretaria: 20 matrículas/enturmações fictícias (duas por mês, fevereiro–novembro; dez novos e dez recebidos de escola externa fictícia), nove remanejamentos de turma e nove saídas (três transferências externas sem destino cadastrado, três cancelamentos, três evasões). Só identidades novas TESTE OPERACAO 2026; 38 operações confirmadas pelos writers canônicos e leitura no banco. Nenhuma conta/permissão/norma oficial alterada.
- [x] Leituras mensais do Mapa conferidas; tela de novembro distingue Novo × Transferência recebida e separa Remanejados; PDF de março baixado. Reader legado map_live_movements não distingue ingresso, mas tela usa map_live_movements_known que distingue; não reportar como bug da tela. Remanejamento mostra fim da turma anterior (dia 04) em vez do início da nova (dia 05): divergência reproduzida, ainda sem alteração normativa.
- [x] Impedimento de entrada do preview corrigido: diagnóstico importava SQL como JavaScript; glob raw preserva inventário. Navegador fresco abriu /auth sem erros; 16 testes de diagnóstico/integridade PASS, build automático OK. Sem publicação.
- [ ] Atribuições/movimentos docentes, aulas/chamada/notas: candidatos de teste disponíveis, mas secretariat_assignment_elements devolve vazio em 2026 e não existe homologação de matriz; três contas docentes abrem Diário sem componente/grade, não foram inventadas regências nem aprovação. Depende de configuração curricular apta e autoridade institucional, não de bypass.
- [ ] Revisar a data do remanejamento no Mapa (tela/PDF) e leitores legados: correção de banco depende de reconciliação/backup recuperável exigidos pelo proprietário antes de DDL; nenhuma migration executada nesta rodada.

## Relatórios de acompanhamento (09/11/2026)
- [x] Refinar espaçamento/hierarquia do PDF e oferecer Word (.docx) no panorama, ficha, visita, providências e roteiro; mesmos alinhamentos, ênfase e anexos autorizados. 111 testes PASS, build automático OK; PDF (2 páginas), Word narrativo (2 páginas) e Word tabela (1 página) inspecionados; título Word azul padrão corrigido para preto. Sem alteração de dados/permissões ou publicação; leitura privada real segue pendente abaixo.
- [x] Incorporar imagens autorizadas como Anexos numerados nos PDFs da visita e da unidade; falha de leitura impede documento incompleto, sem alteração de banco/permissões.
- [x] Adicionar alinhamento à esquerda, centro, direita e justificado, persistido nos campos e reproduzido na tela/PDF com negrito, itálico e listas.
- [x] 197 testes focais PASS; build automático OK; PDF sintético de duas páginas gerado no navegador e inspecionado (texto/alinhamento/anexo/identidade/paginação). Sem publicação.
- [ ] Conferir download privado de imagens e impressão com sessão institucional real: sessão própria indisponível (nenhuma conta corresponde ao solicitante); aguarda entrada autorizada no preview, sem modificar conta ou permissões.

## Restauração das disciplinas (23/10/2026)
- [x] Restaurar os nove componentes autorizados como Padrão do sistema, preservando os 10 IDs existentes (inclusive Educação Financeira); leitor retorna nove padrões em 2027, sem homologação/autoria humana fictícia, sem escrita autenticada/consulta anônima. Reexecução sem duplicatas; 18 testes PASS. Conferência autenticada da tela pendente: emissão de sessão própria não encontrou conta do solicitante.

## Fechamento conjunto solicitado (20/10/2026)
- [x] Padronização 2027: 136 nomes/códigos registrados e seleção conferida no navegador; 0602–0604 validam par, duplicidade e ausência de configuração sem alterar histórico. Criação de turma concreta não exercitada: falta catálogo curricular homologado na data; nomes não substituem etapas.
- [x] Eliminar consultas antecipadas do Início e carga simultânea de blocos administrativos; limitar leituras da Central e remover cascatas da Estação sem ampliar permissões. 160 regressões direcionadas PASS; Administração paginada, Central com abas sob demanda e Estação com fontes limitadas.
- [ ] Reconciliar pendências docentes e entre setores com implementações canônicas existentes; concluir integrações seguras e registrar bloqueadores reais.
- [x] Executar regressões e verificação integrada: suíte completa PASS (7.729 testes), datas, 'hoje' em Brasília, 'Carregando' padronizado e menus por estação corrigidos.

## Continuação solicitada (20/10/2026)
- [x] Administração: contas pelo leitor canônico e atuações em páginas no servidor (50 + continuidade), consultas por sessão com cancelamento/prazo e recuperação independente. 26 testes PASS; Administrador percorreu ambas as listas e recuperou 50 atuações após retenção de 15 s. Leituras de atuações 4 → 1; abertura variável 6,64 s antes e 20,12/12,49/6,37 s depois: sem prova de melhora de tempo global. Demais pendências abaixo continuam abertas, sem homologação presumida.

## Contraste do calendário (20/10/2026)
- [x] Modelo misto exibe totais mensais por período: maio 15/4 e setembro 7/14. Oito testes PASS; conta Supervisão confirmou tela e PDF, preservando datas e total anual de 200 dias.
- [x] Modelo misto: datas de feriados/conselhos pretas e em negrito e CF de 21/12 branco, conferidos na prévia e impressão com Supervisão; sem alterar fatos/outros modelos.
- [x] Apresentação usa instante do servidor; snapshot inválido não vira recusa. Supervisão abriu EJA versão 12 com relógio adiantado dois minutos; 26 testes PASS. Permissões/versões preservadas.

## Acesso docente indevido (19/10/2026)
- [x] Busca administrativa: removida carga integral de 11.147 pessoas; páginas/filtros no servidor, seletores por busca e nomes somente dos IDs visíveis. 14 testes PASS; navegador administrativo confirmou sete resultados TESTE e seleção sem gravação, sem erros/transbordamento. Abertura 23,8 s → mediana 15,3 s local; revisão global continua aberta.
- [ ] Continuação PERF.LOADING.1: Administração agora paginada e recuperação autenticada provada; turmas/permissões medidas sem evidência para novo índice. Pendentes: reduzir leituras dos demais blocos administrativos e continuar portões/listas da Central e demais setores, confirmar bloqueios cruzados e fechar benchmark global. Integrações recusa antes do domínio; leitura positiva depende de conta apta, sem conceder capacidade para teste.
- [x] Integrações: leitura interna por autoridade efetiva, sessão, prazo 15 s e validação; 29 testes PASS (incluem aborto/recuperação e dados malformados), build OK; navegador administrativo confirmou recusa e nenhuma chamada ao overview. Leitura positiva no navegador aguarda conta com capacidade de rede, sem concedê-la para teste.
- [x] Avaliações docentes: consultas montadas somente após autoridade/pathAllowed, chaves por sessão e prazo de 15 s, recuperação explícita inclusive em anexos/cabeçalhos. Corrigido leitor curricular que perdia o contexto do cliente. 35 testes PASS; docente real abriu avaliações e recuperou consulta de itens retida. Conta sem regência vigente: criação/publicação não exercitadas e nenhuma atribuição inventada. Auditoria global de lentidão continua aberta.
- [x] Confirmação inicial da sessão e das permissões limitada a 15 s; login reutiliza a origem compartilhada e oferece recuperação sem assumir saída. 36 testes PASS; consulta de concessões retida no navegador docente mostrou erro recuperável e só quatro consultas de autoridade, nenhuma de domínio; Tentar novamente reabriu Minhas turmas. Não encerra a auditoria global PERF.LOADING.1.
- [x] /administracao deixou de ler cadastros para conta sem capacidade administrativa (48→10 leituras, 16,9→3,6 s). Medição com sessão docente registrada; faltam outros setores.
- [x] Continuação: Central de acessos e Estação administrativa montam leitores só após pathAllowed; espera limitada a 15 s, isolamento por sessão e descarte de respostas tardias. Docente: Central recusada e zero consultas à política/regras/atuações/encerramentos (antes: 5 consultas); testes de montagem sem sessão e docente. Continuação administrativa: ambas abriram; três fontes alheias à trilha administrativa retornaram 403 no loader global, investigação registrada no item PERF.LOADING.1.
- [x] Sessão docente reproduziu o acesso indevido; portões por capacidades removem Gestão Escolar e outras estações, inclusive acesso direto. Diário continua acessível; permissões do banco não foram alteradas. Testes de regressão e navegador com a conta da imagem.

## Mensagens para o usuário (19/10/2026)
- [x] Retirado o “Itaperuna” repetido sobre a imagem; identificação institucional preservada e conferida no navegador.
- [x] Avisos compartilhados traduzem títulos, texto e fragmentos; códigos removidos da Cozinha, execução, governança, diagnóstico e validação do Studio. Erro de tramitação recebe mensagem governada. Varredura preservou mensagens já traduzidas, dados/identificadores e falhas necessárias; não houve mudanças no banco.

## Continuação por perfil — Supervisão primeiro (19/10/2026)
- [x] Painel da rede em consulta: 56 escolas lidas, busca TESTE encontrou uma, detalhe selecionou inep-99999901; reconciliação HTTP 200, sem alerta. Números somente da reconciliação canônica, sem consultas por escola ou estimativas.
- [x] Consultas da Supervisão por autoridade/sessão, limite de 15 s, nova tentativa e falha sem lista vazia; controles por pessoa/capacidade/escola. 59 testes PASS, build OK; Administrador carregou 56 escolas, selecionou escola de teste/2026 e abriu situação sem espera indefinida; acompanhamento recusado pelo reader com mensagem e retentativa.
- [ ] Acompanhamento positivo e gravação no navegador: conta administrativa não tem leitura efetiva na escola consultada; depende de conta com capacidade e autoria humana aptas, sem conceder permissão para teste.
- [ ] Visitas, instrumentos e expedientes oficiais: dependem da implementação dos escritores canônicos e da autoridade efetiva; não simular aprovação ou autoria.
- [ ] Família e Mediador: continuar após a proteção das consultas; vínculos reais e autoria humana não serão presumidos.

## CIECE — velocidade do Mapa da rede (18/10/2026)
- [x] Reduzir os dados transportados sem alterar leitores canônicos, valores ou permissões
- [x] Executar nomes de turmas em paralelo, em lotes limitados, sem consultas individuais
- [x] Conferir totais, filtros, detalhamento e CSV com sessão CIECE; 80,77 s → 22,13 s no navegador local
- [x] Nomes de turmas em leitura única em conjunto (`class_names_for_schools`, 0577/0578): 9,2 s → 0,8 s; página 22,13 s → 11,76 s
- [x] Tentativa de leitura em conjunto único medida e revertida (0579–0581): mais lenta sob as permissões por linha; equivalência provada antes de reverter
- [x] Permissão verificada uma vez por consulta (0582, decisão do proprietário em 18/10/2026): equivalência e fronteira provadas; página 11,8 s → 5,9 s

## Secretaria — complementação solicitada em 17/10/2026
- [x] Registrar os anexos reenviados como referências de termos e ofícios, sem importar pessoas ou atos (modelos já abrangidos pelo plano)
- [x] Conferir o segundo lote de modelos: Educação Especial, justificativa de faltas, pré-matrícula, retirada de aluno, atas, ofícios e Bolsa Família; aproveitar estruturas sem importar fatos pessoais
- [x] 1a. CPF obrigatório desde 01/12/2017 e certidão para anteriores: validação no formulário e no banco, parâmetro versionado, 21 testes e seis limites com sessão escolar
- [x] 1b. Conclusão completa provada com sec.99999901 (escola de teste): 6 limites (2018 sem CPF recusa; 2016 sem certidão recusa; 2016 com certidão, 2018 com CPF e 30/11/2017 com certidão aceitos; 01/12/2017 só com certidão recusa). Alunos de teste: "TESTE CPF …"
- [x] 2. Fila de vagas da escola (/secretaria/fila-de-vagas): pedido com protocolo SV-ano-nº, ordem de protocolo por etapa (padrão do sistema), convocar com prazo (padrão 5 dias), matriculado/não compareceu/desistiu/cancelar/voltar à fila; testado com sec.99999901 (pedido "TESTE FILA ALUNO UM"); comprovante A4 em PDF por pedido
- [x] 3. Termos na ficha do aluno (uso de imagem, ciência de faltas, saída desacompanhada): texto versionado, PDF A4 para assinar, resposta real do responsável com histórico; testado com sec.99999901 (outra escola recusada)
- [x] 4. Proteção judicial na ficha: impedimento de retirada/medida protetiva/guarda, alerta "NÃO ENTREGAR a…", teor e mandado sigilosos com registro de cada abertura, encerramento com motivo; testado com sec.99999901. Falta: aplicar o alerta à Família e a futuras telas de retirada
- [ ] 5. Atestados médicos integrados à frequência
- [ ] 6. Notificação automatizada de infrequência pelo canal canônico
- [x] Configuração versionada dos avisos em Parâmetros: RPCs 0570 versionam texto/regra atomicamente, seção frequência, sem criar vínculos; 11 testes PASS e build OK.
- [ ] Gravação da configuração pelo navegador: Administrador e Supervisão não possuem a capacidade efetiva exigida na sessão. Nenhuma permissão foi fabricada; modelo não ativado. Definir autoridade efetiva de comunicação para permitir uso.
- [x] Continuação: emissão ligada à comunicação canônica (0569), reutilização do aviso no mesmo dia/período, PDF usa contagens emitidas; 8 testes PASS, consulta autenticada e atualização sem erros na escola de teste.
- [ ] Entrega digital de infrequência ponta a ponta: nenhum modelo/regra de destinatários e nenhum responsável autorizado na base; não fabricar configuração/autoria/vínculo. Não há envio externo nem varredura automática. Emissão/retentativa com chamada sintética ainda precisa de prova integrada.
- [x] 7. Monitoramento vacinal: ficha do aluno registra em dia/pendente (prazo 30 dias), histórico append-only, testado
- [x] Prazo vacinal em Parâmetros: padrão 30 dias; writer usa o valor vigente e preserva prazos antigos. 8 testes passaram; admin abriu o valor e edição; Secretaria registrou pendência em TESTE CPF C com prazo 16/11/2026 no navegador.
- [x] Motor vacinal: teste transacional com 45 dias confirmou novo prazo e preservação do anterior; revertido, padrão permanece 30. Alteração pelo formulário do Administrador ainda não exercitada.
- [x] Proteção na Família implementada: indicação/retirada explícitas na ficha, aviso genérico sem teor/documento; testes SQL com papel authenticated provaram destinatário, não destinatário, concorrência, IDOR e tabela inacessível; fixtures revertidas.
- [ ] Proteção na Família ponta a ponta no navegador — não há vínculo de responsável na base (0 autorizações); não fabricar autorização humana. Demais fluxos recentes seguem com verificação pendente.
- [x] 8. Ofícios: emissão com sec.99999901, leitura na lista, PDF A4 de 5 páginas inspecionado e cancelamento com motivo; documento explicitamente sintético e sem assinatura humana.
- [x] 9. Listagens: conta da escola de teste leu 3 alunos e baixou PDF/Excel; PDF inspecionado. Paginação da tela substitui corte de 300 e leitura paginada recusa total truncado.
- [x] 10. Atendimento domiciliar/hospitalar: abertura, atividade e encerramento pela ficha de TESTE CPF C no navegador; histórico lido na tela e no banco, sem diagnóstico real.
- [x] 11. Relatórios: sem CPF, aniversariantes, vacinação pendente e renovação pendente 2026→2027 (própria escola)
- [ ] Provar cada fluxo com sessão escolar, testes de isolamento e inspeção dos documentos
- [x] Revisão atual: infrequência voltou a abrir na Secretaria; Ofícios/atendimento/avisos não apresentam erro como lista vazia (3 regressões, 8 testes focados PASS); PDF/Excel e fluxos de teste conferidos; build OK.
- [ ] Infrequência: emissão com chamada sintética e prova numérica da agregação ainda pendentes; integração canônica implementada na ação de emitir, automação em segundo plano não implementada. Abertura da consulta autenticada provada.

- [x] 1. Voltar o design anterior (início e menu originais; tela azul desligada)
- [x] 2. Início por setor (até 6 cartões) e menu enxuto
- [ ] 3. Tirar travas e textos técnicos, setor por setor ([x] Secretaria, [x] Direção, [x] Orientação, [x] Supervisão, [x] CIECE, [x] Inclusão, [x] Alimentação; DP: páginas Departamento Pessoal/Gestão de Pessoas conferidas pelo Administrador, sem conta própria de DP encontrada; Professor e Família aguardam conta apta, sem troca de senha real)
- [x] Alimentação: reabertura após correções confirmou ausência dos avisos indisponíveis de saldo/conversão, sem erros; DP: escola de teste selecionada e painel com seis turmas conferido; 27 testes focados passaram. Conferência de abertura e leitura, sem atos oficiais de teste.
- [x] 4. Unificar cadastros: /cadastro/*, /chamada e /numeros levam às telas oficiais; dados das planilhas preservados
- [ ] 5. Conferir cada setor no navegador

- [x] Diário de Classe — novo visual (tela única, abas, semana, cartão da aula, tabela, quadros)
- [x] Diário — campo "Recursos utilizados" (gravado com histórico)
- [x] Diário — chamada direta na tabela (mesma gravação oficial da tela de chamada); conteúdo e notas seguem nas telas próprias
- [ ] Diário — provar a chamada direta com conta de professor e aula registrada

- [ ] Parâmetros por setor: atalhos de Matrículas/Avaliação nas telas desses setores; onda 3 (capacidade máxima de turma, prazo de protocolos, limiar de infrequência, carga contratual) com padrão editável
- [x] Registrar jornadas escolares de 2026 como base histórica das turmas, sem alterar calendário, matrículas ou grade docente
- [x] Registrar confirmação do merge comum da PR #1 lovable-sync → main, commit 03ad07913e5f153b40893dbce215cda6ea8086c1
- [x] Registrar os lotes de mapas estatísticos enviados como referência histórica de 2026, sem vigência operacional antes de 2027
- [x] Registrar/conferir o lote de 10 mapas estatísticos reenviados em 2026, mantendo idempotência e sem duplicar registros
- [x] Registrar/conferir novo lote de 10 mapas estatísticos de 2026, mantendo idempotência e sem duplicar registros
- [x] Registrar/conferir novo lote de 10 mapas estatísticos rurais de 2026, mantendo idempotência e sem duplicar registros
- [x] Registrar/conferir lote de 5 mapas estatísticos de 2026, mantendo idempotência e sem duplicar registros

- [ ] Enturmar 35 alunos novos de 2026 com turma ambígua (aba "Para decidir" de proposta-enturmacao-alunos-novos-2026.xlsx) — aguarda decisão do proprietário
- [ ] 21 nomes parecidos e 18 sem nascimento — aguarda decisão

- [ ] 43 professores da rede sem login (22 nome parecido na folha, 21 fora da folha) — deixado para depois pelo proprietário
- [x] Disciplina de cada professor nas turmas (parcial, 18/10/2026): catálogo de 10 componentes criado; 255 atuações com disciplina única gravadas a partir da planilha oficial 5º/9º ano (ago/2026); 162 com mais de uma disciplina possível e demais fora do escopo da planilha ficaram sem disciplina
- [x] Conferir a possibilidade de resolver as disciplinas ambíguas pela referência de turma: 138 linhas revisadas, 25 linhas com múltiplas disciplinas; nenhuma declara qual disciplina corresponde a cada turma. Integridade das 255 atuações já preenchidas: nenhuma referência de componente/turma ausente.
- [ ] Completar as 162 atuações ambíguas — aguarda indicação explícita de professor × turma × disciplina; nenhuma nova atribuição gravada nesta conferência e nenhuma regência canônica/homologação presumida.

## Mapa Estatístico — especificação SIGEM 2.0 (16/10/2026)
- [x] Etapa 1: impressão A4 paisagem azul/branco, capa opcional, modelos Institucional/Administrativo, rodapé "Página X de Y", assinaturas manuais
- [x] Etapa 2 (mapa declarado 2026): tabelas da Seção III por etapa × turno (1º/2º/3º/integral) e Seção II em grade por ano
- [x] Etapa 3: Seção IV em A–D + E Remanejados (grupamento próprio) com nome/ID/data e Seção V por categorias A–K
- [ ] Etapa 4: editor de aparência salvo (fonte, cores, margens) e fotos oficiais da capa (aguardam envio)
- [x] Reconstrução do Mapa: PDF direto A4 deitado com paginação física real, estrutura I–VI fiel (A–D, A–K, visitas), sem estados técnicos
- [x] Mapa vivo: tela e PDF montados dos registros da escola (turmas, entradas/saídas, pessoal A–K, visitas) para todas as escolas e meses
- [ ] Mapa: etapa das turmas sem etapa no cadastro (planilha turmas-sem-etapa-2026-2027.xlsx enviada, aguarda preenchimento); cargo dos professores sem matrícula ligada; nomes de turmas do mapa declarado 2026
- [x] Mapa: Conferência em aba própria do Mapa da escola (já existente)
- [x] Mapa: CIECE congela as movimentações do mês; registros posteriores entram no mês seguinte com observação
- [x] Matrícula: forma de ingresso (aluno novo × transferência, escola de origem da rede/privada/outra)

## Conta de escola sem seletor de escola (16/10/2026)
- [x] Contas de Secretaria/Direção/Orientação: nenhuma tela pede para escolher a escola; dados sempre só da própria escola (Quadro docente, Turmas e demais)
- [x] Turmas: lista "demorou demais" na conta da Secretaria

## Ficha de Matrícula — impressão A4 (16/10/2026)
- [x] Conferir com sec.33001987 a abertura da Secretaria, prévia da rematrícula (541), busca com campos obrigatórios e câmera simulada 3x4; entregar PDFs sintéticos inspecionados
- [ ] Concluir transferência, salvamento de foto e renovação no navegador — falta fixture descartável com identidade exata e transição apta; não usar os 541 alunos reais
- [ ] Provar óbito com gravação e bloqueio — falta ambiente/fixture com descarte documentado; registro é irreversível e cleanup atual não o remove
- [x] Modelo preenchido e em branco, PDF direto, impressão, anexo de Educação Especial e Controle de Renovação
- [ ] Homologação visual — aguarda conferência do proprietário nos PDFs de exemplo
- [ ] Campos sem fonte no SIGEM (ver docs/ficha-matricula-impressao.md) — aguarda decisão

## Mapa da rede — permissão uma vez por consulta (18/10/2026)
- [x] Leitura em lote com verificação de capacidade única (0582): equivalência provada em 8 escolas × 4 fontes; fronteira negativa com conta de escola OK; Mapa da rede em 5,9 s (era 81 s)

## Login do professor (19/10/2026)
- [x] Resumo diário: aulas registradas × horários previstos × vínculos explícitos, sem consulta adicional; fontes não lidas indisponíveis. 37 testes PASS, build OK; navegador confirmou portão de senha e zero consultas antecipadas. Carga do período e conferência real continuam pendentes.
- [x] Continuação: PDF retenta com mesma identidade/bytes/hash em memória; download confirmado reutiliza emissão, clique duplo e resposta após desmontagem recusados. Testes passaram; emissão real continua aguardando conta docente apta.
- [x] Continuação: mediação vigente consulta só após autoridade pessoal e espelho aceitos; conta/revisão/contexto isolados, resposta validada, prazo de 15 s, erro e retentativa. 32 testes focados PASS; navegador em /diario preserva troca de senha e zero consultas antes dela, build OK. Mediação positiva no navegador aguarda conta apta.
- [x] Continuação atual: PDF A4 de registro de aulas por regência, motor comum e emissão com hash exato antes do download; sem notas/chamada/assinatura presumida. Leitura em páginas ordenadas recusa truncamento; 52 testes PASS. PDF sintético de 3 páginas inspecionado, início/fim preservados; navegador preserva portão de senha. Emissão real aguarda conta docente apta.
- [x] Continuação atual: envio de aula/chamada único com prazo de 15 s e UUID confirmado; erro preserva formulário, incerteza mantém payload/identidade para retentativa, conta desmontada ignora resposta. 30 testes PASS; navegador confirmou portão de senha e zero consultas antes dele. Gravação real aguarda troca de senha pelo titular; PDF segue pendente.
- [x] Continuação atual: Meus diários, horários, aulas e chamada com chave conta/revisão, prazo de 15 s, resposta validada e nova tentativa; 23 testes passaram, build OK. Navegador: portão de senha preservado, zero consultas do Diário antes dele. Fluxo completo aguarda troca da senha pelo titular.
- [x] Continuação: anexos SIPE com erro/carregamento/retentativa, acesso privado e isolamento por conta; planejamento sem leitura antes da sessão. 44 testes passaram, build OK. Navegador confirmou troca de senha obrigatória; envio/abertura reais aguardam conta apta.
- [x] Continuação: correção oficial antes do cartão avulso; consultas por conta/sessão/versão com prazo e retentativa, gabaritos em paralelo limitado e descarte da conferência ao trocar prova/versão. 18 testes passaram; build OK; navegador confirmou o portão de troca de senha, sem expor a correção. Gravação real ainda não verificada.
- [x] Pendências: consultas isoladas por conta/sessão, prazo de 15 segundos, resposta validada, erro explícito e nova tentativa; ausência não vira zero.
- [x] Corrigir montagem antecipada durante verificação da senha inicial: falha fechada, limite de 15 segundos e confirmação por conta.
- [ ] Continuação solicitada: integrar acompanhamento dos alunos ao início, proteger consultas por sessão e conferir estados de falha sem apresentar ausência de dados como zero
- [x] CPF centralizado em todo o sistema + conferência em Diagnóstico
- [x] Mural de avisos da rede na tela inicial do professor (escolas das atuações vigentes)
- [x] Pendências próprias de planos/provas com a OP e aulas registradas sem chamada nos últimos 14 dias
- [ ] Painel: chamada do dia pendente, alunos em risco, pendências SIPE/SIA
- [ ] Contagem aulas dadas × carga prevista; Diário completo em PDF A4 (registro de aulas em PDF implementado; notas/frequência e conferência real ainda pendentes)
- [ ] Pauta AV1/AV2/IV/PA e consolidado da turma (média: regra ainda sem lugar, aguarda decisão)
- [ ] Correção por câmera e anexos SIPE: serviços canônicos integrados e protegidos; gravação/envio/abertura no navegador aguardam conta docente apta.
- [ ] PEI/PAEE/relatórios evolutivos e atendimento domiciliar no acesso do professor
- [ ] Bilhetes individuais às famílias
- [ ] Teste com conta de professor — sessão autorizada m504211 emitida; exige troca da senha inicial pelo titular. Não alterar senha real nem dispensar proteção; fluxos completos aguardam conta apta.

- [ ] Alimentação Escolar (em andamento; feito: confirmação de itens zerados, recebimento com data real, NF, checklist e não conformidade; diário da cozinha e filtros feitos; cardápio 4 semanas feito; faltam teto, ANAE, distribuição, POPs/etiquetas, remanejamento): implementar especificação enviada (especificacao_setor_alimentacao_escolar_sigem_lovable.md)
- [x] Novo visual 2026: sidebar azul-petróleo, fundo creme #FBF9F6, vidro suave, cantos 12-16px, títulos serifados
- [x] Barra lateral premium (marca compacta, busca integrada, grupos COMEÇAR/MEUS AMBIENTES/ESCOLA E PESSOAS/SISTEMA, ícones com hover) e topo translúcido fixo (busca pílula Ctrl K, sino, escola, ajuda, avatar)
- [x] Início: saudação serifada com data, 5 ações rápidas coloridas, "Para você hoje", "Destaques e alertas" com status de integração

## Transformação do SIGEM (pedido 23/10/2026)
- [ ] Auditoria e proteção da arquitetura
- [ ] Identidade visual (design system premium) — seguir Etapa 2 enviada
- [ ] Navegação: menus e layout global — seguir Etapa 3
- [ ] Página inicial: central de trabalho por perfil — seguir Etapa 4
- [ ] Ambiente docente: Sala de Aula e Planejamento — seguir Etapa 5 e o texto SIA_e_SIPE-3 enviado
- [ ] Gestão: Relatórios e Quadro Docente — seguir Etapa 6
- [ ] Documentos: Acervo Documental — seguir Etapa 7
- [ ] Validação final — seguir Etapa 8
- Ordem decidida: Etapas 1–4 (fundação compartilhada) concluídas e validadas antes dos módulos; números/agendas da imagem são ilustrativos, sempre dados reais

- [ ] Ligar SIGEM ao ChatGPT e Codex (aguarda publicar e o usuário adicionar o conector)
- [x] Deliberação CME 3/2026 gravada e aprovada; turmas 10/20/30 (2026 e 2027) ligadas ao Anexo II; 70 atribuições docentes de teste com troca de regência em 01/07 e transferência de professor em 31/08/2026
- [ ] Liberar leitura das correspondências posição→matriz e do desenho das matrizes para contas de setor (alteração interrompida por tempo esgotado no banco; refazer)
