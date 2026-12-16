# Diagnosticar

Ordem de procura: registo do erro (hora, mensagem) → código no espelho do repo → mudança recente (git log do
espelho) → dados (o retrato da operação).

Armadilhas já vividas:
- Um exit 0 ou um 200 não prova nada: o erro vem no texto (skill `anti-falso-positivo-involucro`).
- Fallback mascara: desligá-lo para provar o nível que interessa (CLAUDE.md global §3).
- Tarefa agendada a falhar (ex.: decisor-varrer, 14/12): ler o registo do pg_cron, não adivinhar a causa.
- Sem acesso a uma fonte, diz-se "não consigo ver X", nunca uma causa inventada.

Sobe a Sonnet só aqui, quando o erro é difícil, e escreve porquê.
