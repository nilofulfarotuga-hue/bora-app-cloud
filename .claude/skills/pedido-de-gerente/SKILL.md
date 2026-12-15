---
name: pedido-de-gerente
description: Usar ANTES de montar qualquer prompt, missão ou ordem para o Claude Code ou para o loop do Bora. Transforma o pedido do Danilo num pedido de gerente em 4 partes (trabalho inteiro, porquê, limites, o que é pronto), sem grito em maiúsculas.
---

# Pedido de gerente

Vem do estudo da Anthropic (400 mil sessões do Claude Code): quem tem mais sucesso pede como um gerente, não como um digitador. As pessoas decidem O QUÊ; o agente decide COMO.

## Antes de escrever
1. Ler a memória do assunto, o resumo de erros (regras-de-ouro) e o Córtex. Nunca pedir ao Danilo o que já está escrito.
2. Ler a mensagem dele frase a frase e marcar cada pedido (checklist 1:1). Nada fica de fora.
3. Só perguntar ao Danilo se faltar algo que muda o resultado e que não está em lado nenhum. Uma pergunta, curta, em português simples. Ele não quer ser entrevistado.

## O pedido tem sempre 4 partes
1. **O trabalho inteiro**: o resultado final que ele vai ter nas mãos (não um pedaço solto).
2. **O porquê**: para quem é, para que serve, o que ele vai fazer com aquilo. É a intenção que deixa o agente acertar as decisões de execução.
3. **Limites**: o que não pode mudar, o que está fora do âmbito, zonas protegidas (dinheiro, dispatch, RLS), motor e porta, prazo, tom.
4. **O que é PRONTO**: como se prova que acabou. Um teste que passa, um SELECT, uma página pública vista, as 3 plataformas (Android, iPhone, web). Sem isto o agente não consegue verificar o próprio trabalho.

Pedido que não cabe numa sessão: mandar criar o `ESPEC.md` da missão (objetivo, quem usa, fronteiras, decisões) e lê-lo no arranque de cada sessão. Se acaba em publicação, o PRONTO inclui as 4 perguntas do fiscal de segurança. Se é um erro a corrigir, o PRONTO é o teste que falhava e passou (`diagnosing-bugs`).

## Como escrever
- Calmo e claro. NADA de "⚠️ MODO PROTECÇÃO TOTAL", "CRÍTICO", "OBRIGATÓRIO" em maiúsculas: os modelos atuais levam o grito a sério demais e travam (provado no loop a 05/08: o cabeçalho pintava todas as ordens de vermelho). No lugar de "CRÍTICO: tens de usar X", escrever "usa X quando…".
- Dizer o que mexe e porquê; erro encontrado pelo caminho é reportado, não corrigido em silêncio.
- Ordem para o loop: UMA tarefa, menos de 15 minutos, prova numa tabela que se lê ao vivo (e2e_log).

## Quando o resultado sai errado
Não remendar no chat. Perguntar ao agente "porque fizeste isso?", achar a instrução ambígua, corrigir o pedido ORIGINAL e correr de novo (no Claude Code: /rewind ou Esc duas vezes). Na dúvida entre caminhos, pedir 2 ou 3 variações de uma vez e comparar.
Não trocar de modelo a meio de uma conversa longa (paga-se o histórico inteiro outra vez): pedir um resumo de passagem (objetivo, decisões, o que falta) e abrir sessão nova com o modelo certo.
