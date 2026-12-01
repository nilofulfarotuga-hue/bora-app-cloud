---
name: detox-sistema
description: Limpeza do sistema do Bora de 2 em 2 semanas (ou quando o Danilo pedir) — memória, Córtex, skills, conectores e tarefas agendadas. Corta o que está repetido, velho ou contraditório antes que trave o trabalho.
---

# Detox do sistema

Vem do relatório da Anthropic de outubro de 2026: as instruções permanentes cresceram de centenas para 8 500 e o trabalho de organizar os agentes passou de 10% para 22%. Regras velhas que contradizem as novas, skills duplicadas, conectores partidos e tarefas que falham caladas fazem o agente errar. Faz-se até ao fim, no mesmo trabalho, sem deixar partes "para a próxima".

## Os 5 pilares
1. **Memória** (ficheiros do Claude.ai): ficheiros perto do limite, ficheiros repetidos (mesmo assunto, aliases iguais), regras que se contradizem, estado antigo dado como atual. Ficheiro grande e vivo → resumo curto "LER PRIMEIRO" + o grande marcado como ARQUIVO (nada se perde). Resumo de erros: o regras-de-ouro tem de continuar a ter todas as regras novas de erros-aprendidos.
2. **Córtex**: páginas gigantes (ex.: ideias-videos-danilo). Histórico vai para uma página -arquivo na tabela claude_ai_memoria (cópia completa primeiro, só depois encurtar), fica o que o Danilo mandou, as regras e o estado mais recente.
3. **Skills** (.claude/skills/): duplicadas, que contradizem as regras atuais, ou que nunca são usadas.
4. **Conectores**: os que dão erro ou pedem nova ligação. Fazer uma chamada de teste a cada um.
5. **Tarefas agendadas**: as que falham caladas. Ver a última corrida de cada uma e se fez mesmo o que devia.

## Regras
- Verificar antes de afirmar (SELECT, abrir o ficheiro, ver a última corrida). Nunca dizer "contraditório" sem confirmar qual das duas regras é a verdadeira.
- Nada se apaga sem cópia: juntar primeiro, apagar o repetido só depois de o conteúdo útil estar no ficheiro principal.
- Não mudar preços, comissões nem regras de negócio — só arrumar.
- No fim, relatório ao Danilo em 4 blocos (estilo relatorio-4-blocos): o que precisa de ti, se ficou feito, o caminho curto, o que falhou e porquê.
