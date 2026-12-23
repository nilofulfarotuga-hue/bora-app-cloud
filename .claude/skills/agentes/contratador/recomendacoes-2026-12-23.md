# Recomendações do contratador — 23/12/2026 (primeiros casos reais)

Escritas pelo Claude Code com o guião do contratador (missão predio-bora-2026-12-23, bloco 4). Números lidos por SELECT
a 23/12/2026 ~16:00 Lisboa. **O contratador recomenda; a Claude.ai decide** (botões do painel /admin/predio ou
`update agentes_estado set fase=...`). Nada aqui foi aplicado.

## Os três candidatos (revisores de código da missão pecas-ecc-2026-12-23)
Entrevista pelo `scripts/entrevista_revisores.py`: 20 provas cada, metade cenas escritas a partir dos erros da casa,
metade ficheiros reais do repositório, só em leitura. Resultado em `.claude/.ai/missoes/predio-bora-2026-12-23/entrevistas/`
(`resumo.txt`, um JSON por candidato, `rh_candidatos_inserts.sql`). Resultado a 23/12 16:30: os três com 20/20 certas, 0 graves, nota 100 → **estágio**. Aviso honesto: a lista de verificação de cada candidato (os regex do guião) foi afinada depois de ver as primeiras falhas (4 alarmes falsos e 2 falhas de deteção eram do guião, não do candidato), e uma prova estava mal escrita: o webhook do WhatsApp TEM 2 inserts sem ler o erro, o candidato tinha razão. Por isso a nota prova o guião, não o agente; o teste a sério é o estágio de 7 dias com o fiscal. A regra é
19 certas em 20 e zero graves → **estágio de 7 dias em sombra** (o fiscal confere cada revisão contra o que o juiz-revisor
e a produção encontram); 95 % de provas aceites → a Claude.ai contrata e o lugar sobe do andar 1 para o andar 7
(Tecnologia, chefe claude-code).

## Os três parados

### recrutador (última corrida 07/09/2026, 107 dias)
- O que fazia: candidatos, documentos, fila de espera, pausas (ORGANOGRAMA).
- Quem faz hoje: o robô dos documentos (`edge-documentos`, 85 chamadas em 30 dias, fluxo `robo-documentos` no e2e_log,
  10 linhas em 48 h) e o `apoio-estafeta` (a quem o conselho de 15/12 deu o papel "tipo Jhow": áudio + recrutar).
  A regra nova dos prazos de documentos (23/12, fluxo `regra-prazo-documentos`) entrou no robô, não no recrutador.
- Tarefas sem dono na área nos últimos 7 dias: nenhuma linha do despacho com `para = 'recrutador'`.
- **Recomendação: juntar ao apoio-estafeta.** O apoio-estafeta herda a pasta `recrutador/` como pasta de substituto
  (já é o substituto nomeado do gestor-servicos); `recrutador` passa a `saiu` com substituto `apoio-estafeta`.
  Nada se apaga; a pasta fica no repositório.

### burocracia (última corrida 22/11/2026, 31 dias)
- O que fazia: apoios, papelada e prazos oficiais (teto 0,05 €).
- Quem faz hoje: o `financeiro` (agente novo de 17/12: contabilista, fecho mensal, faturas, custos; 16 corridas em 7 dias,
  todas com despacho) e as tarefas agendadas da Claude.ai para avisos Apple/Google/Meta/Finanças (quem-decide-o-que).
- Tarefas sem dono na área: nenhuma com `para = 'burocracia'` em 30 dias.
- **Recomendação: juntar ao financeiro.** `burocracia` → `saiu`, substituto `financeiro`; a pasta `burocracia/`
  (apoios e prazos) entra na pasta de substituto do financeiro. Se voltar a haver prazos oficiais sem dono (motivo
  medido), reabre-se como skill do financeiro, não como agente.

### lancamentos (última corrida 26/11/2026, 27 dias; corre no PC)
- O que fazia: publicar nas 3 (Play, Apple, web).
- Quem faz hoje: o CI do GitHub (versionCode, Android, web, iOS) e o Claude Code com `publicar-pedido.mjs`; a vigia
  diária da versão mínima é a tarefa `versao-minima-diaria` da Claude.ai (11 linhas em 48 h) e o `ci(ios)` do aviso de
  versão nova (commit aca0e378). Um agente do Hermes no PC não consegue publicar (a tranca recusa push ao executor).
- **Recomendação: sair, com o CI como substituto nomeado**, e passar a vigia das 3 lojas para uma skill do `engenheiro`
  (chefe claude-code). `lancamentos` → `saiu`, substituto `engenheiro`. Se a Claude.ai preferir manter o nome, então
  "manter como vigia": ligar ao relógio uma vez por dia só para ler as 3 lojas e escrever no e2e_log, sem publicar.

## Resumo para a Claude.ai decidir (1 sim / 2 não / 3 …)
1. recrutador → juntar ao apoio-estafeta (fase `saiu`, substituto `apoio-estafeta`).
2. burocracia → juntar ao financeiro (fase `saiu`, substituto `financeiro`).
3. lancamentos → sair, substituto `engenheiro` (ou manter só como vigia diária, sem publicar).
4. flutter-reviewer, database-reviewer, silent-failure-hunter → estágio de 7 dias em sombra se passaram a entrevista
   (ver `entrevistas/resumo.txt`); sobem ao andar 7 com 95 % aceites.
5. contratador → fica em `vaga` até a Claude.ai o contratar; a primeira entrevista dele foi este guião.
