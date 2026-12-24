# Estágio, contratação e saída

## Estágio (7 dias em sombra)
- Fase `estagio` em `agentes_estado` (botão "Mandar para estágio" em /admin/predio ou decisão da Claude.ai).
- O estagiário recebe as tarefas da área **em cópia**: responde, mas a resposta não sai para fora (sem mensagens, sem
  escrita, sem publicar). Quem faz a sério continua a ser o titular ou o substituto.
- O fiscal confere **todas** as respostas do estagiário contra a resposta real aceite. Conta-se `aceites / total`.
- Sobe a contratado com **95 % de provas aceites** em pelo menos 20 tarefas e zero erros graves. Menos: mais 7 dias
  (no máximo duas vezes); depois sai.

## Contratação
- O contratador escreve a recomendação (números, provas, skills dadas, substituto nomeado) em `rh_candidatos` e no
  `e2e_log`. **A Claude.ai aprova** (botão "Contratar" no painel ou `update agentes_estado set fase='contratado'`).
- O contratador nunca aprova as próprias contratações, nunca mexe no fiscal nem no próprio cargo.

## Saída e suspensão
- 3 chumbos seguidos do fiscal → volta ao estágio.
- Erro grave (dinheiro, dados pessoais, mensagem a terceiros, prova inventada) → `suspenso` na hora, Claude.ai avisada.
- 30 dias sem trabalho (`ultima_corrida` e sem linhas no despacho) → revisão: manter, juntar a outro ou sair.
- Quem sai fica `saiu`, com substituto nomeado e histórico guardado em `agentes_corridas`/`despacho`. **Nunca se apaga.**

## Revisão dos parados a 23/12/2026 (primeiros casos)
Ver `recomendacoes-2026-12-23.md` nesta pasta: recrutador (07/09), burocracia (22/11), lancamentos (26/11), e as três
entrevistas dos revisores de código.
