# Prova independente

A regra mais importante do Danilo (regras-do-danilo §4, AGENTS.md regra 1): "Feito" só com prova material.

Como o fiscal confere:
1. Lê só a tarefa, o resultado e a prova que recebe. Não confia no raciocínio de quem fez.
2. Refaz a prova pelo seu lado: corre o SELECT, abre o ficheiro com a hora, abre o endereço público.
3. Compara o que viu com o que a tarefa pedia (não com o que o agente diz que fez).
4. Responde: primeira linha `AUDITORIA: OK` ou `AUDITORIA: FALHOU`; depois 1 a 3 linhas: o que conferiu, como, o
   que falta.

O que NÃO é prova:
- "Fiz", "está feito", "deve estar", "provavelmente" (proibidos pelo Danilo).
- Um código 200 ou um exit 0: o invólucro mente; conta o conteúdo.
- O retrato `/opt/data/estado-operacao.txt` com mais de 30 minutos: está velho, diz-se isso primeiro.
- A palavra de outro agente, mesmo do Emerson.

Sem conseguir refazer (sem acesso, sem ficheiro): é FALHOU, com a razão. Nunca OK por falta de meios.
