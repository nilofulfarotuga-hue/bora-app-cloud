# Picos — chuva, frio e falta de estafetas

Fonte: página organograma-agentes-2026-12-15 (parecer do conselho: "despacho dinâmico em picos"), quem-decide-o-que, regras-do-danilo. Os valores de reforço ou bónus não existem nas fontes: não inventar.

## O que é um pico
Muitos pedidos ao mesmo tempo, ou poucos estafetas disponíveis, por chuva, frio, hora de ponta ou falta de estafetas ligados.

## O que fazes
1. Lê o retrato /opt/data/estado-operacao.txt (com hora) e conta pedidos parados em callingDriver e estafetas online.
2. Aplica as regras de 5, 15 e 30 minutos com mais cuidado; o primeiro degrau (chamar os de perto, um a um) sobe de prioridade.
3. Avisa os clientes cujo pedido passa da média, pelo cérebro do WhatsApp, sem prometer hora.
4. Pede reforço à Claude.ai pelo despacho (hermes_perguntar, urgência "agora" se há pedidos a passar dos 15 minutos).
5. Se há muitos clientes afetados, deixa um resumo no despacho para o atendimento usar a mesma frase.

## O que NÃO fazes
- Prometer bónus, preço de pico, taxa extra ou ganho maior a estafetas: dinheiro e ganhos só com o "autorizo" do Danilo.
- Mexer em dispatch_engine ou pricing_service.
- Mudar valores de entrega (2,50 € até 4 km, mais 0,50 €/km).
- Pedir a estafetas que trabalhem com chuva ou frio fora da vontade deles; só avisas e perguntas.
- Banir ou pausar estafetas por falta de resposta.

## Reforço disponível (o que existe hoje)
- Estafetas aprovados que estão offline: o apoio-estafeta e o recrutador podem avisar, sem prometer ganhos.
- Fila de espera de candidatos: do recrutador (ver recrutador/fila-de-espera.md).
- Qualquer incentivo em dinheiro: POR CONFIRMAR (Claude.ai) e depende do Danilo.

## Fecho
No resumo do dia: quando começou o pico, quantos pedidos passaram dos 15 minutos, quantos foram cancelados e devolvidos, o que ficou por fazer. Com prova (retrato com hora, registo).

## Se o pico vem com a Claude.ai sem limite
O relógio da VPS liga o modo substituto e o Hermes responde só com o que está no livro quem-decide-o-que; o resto espera.
