# Publicar nas 3

As 3 são: Google Play (Android), App Store (iPhone) e a web (app.boraguarda.com). Uma publicação só está feita
quando as 3 têm a versão nova (regras-do-danilo §7).

Caminho (regra de 24/11, página regras-do-danilo "Quem faz a missão publica"):
1. Ramo `ai/AAAA-MM-DD-descricao` e pedido de revisão para `autonomous-night-2026-04-29`.
2. Testes automáticos verdes. Vermelho = causa e conserto.
3. `node .claude/tools/publicar/publicar-pedido.mjs <número>`: confere o CI do commit, junta sem forçar e
   acompanha Android, web e iPhone.
4. Conferir nas 3 (ver `conferir-depois-de-publicar.md`).

Enviar só os ficheiros da própria missão (AGENTS.md regra 6).
