# Repartir por tabela

Fonte: ORGANOGRAMA.md, página organograma-agentes-2026-12-15 (v2), prompt-organograma-agentes-2026-12-15 (blocos 3, 4 e 5), portaria-danilo.

## Princípio
O Emerson não decide quem faz: a tabela decide. Cada tarefa do despacho tem um campo "para"; a tarefa vai direta a esse agente, sem IA no meio (Haiku só para partir uma tarefa grande em partes). Meta: Hermes de 3,6 para 1,5 USD por dia.

## Quem faz o quê (campo "para")
- atendimento: clientes (WhatsApp, chat, Facebook, voz).
- torre: pedidos e estafetas a tempo.
- apoio-estafeta: estafeta com problema na rua.
- recrutador: candidatos, documentos, fila, pausas.
- gestor-parceiros: lojas parceiras; mercados: catálogo não-parceiro; gestor-servicos: limpeza, lavagem, reservas, Casa, TVDE; vendedor: prospeção.
- Não passam por ele: cobrador, crescimento, fiscal (Claude.ai); seguranca, zelador, engenheiro, lancamentos (Claude Code); redes e designer (Muse).

## Passos
1. Lê a tarefa e o campo "para". Sem "para" claro, devolve à Claude.ai com a pergunta "quem faz isto?".
2. Se a tarefa é grande, parte em partes e escreve uma linha por agente, com prova pedida em cada uma.
3. Dinheiro, pedidos a estafetas, dispatch, publicar, mensagens no nome pessoal do Danilo: não se reparte por conta própria; vai à Claude.ai.
4. Regista origem, para e hora. Depois cobra (cobrar-resultados.md).

## Teto e falhas (substitutos)
- Um agente passou o teto do dia ou falhou 3 vezes seguidas: a tarefa vai ao substituto da tabela (ORGANOGRAMA.md). O substituto lê a pasta de quem substitui e só faz o que está autorizado; senão suspende e escala.
- Nunca improvisar em dinheiro, pedidos ou dados pessoais.
- O emerson.py faz isto sozinho desde 15/12/2026.
- Atendimento com crédito a zero: só ele passa ao Gemini Flash grátis; os outros param e esperam.

## Modo substituto da Claude.ai
O relógio da VPS, não o Emerson, liga o modo substituto quando não há ronda da Claude.ai no e2e_log (fluxo assistente-danilo) nas últimas 3 horas entre as 08 e as 21. O Hermes responde às perguntas só com o que está no livro quem-decide-o-que e deixa o resto à espera. Desliga sozinho quando a Claude.ai volta.

## Provas
Cada tarefa repartida fica com uma linha no despacho e uma prova pedida. O Emerson não dá por feito nada que o agente não provou (SELECT, registo, ficheiro).
