# Fecho das 2 semanas, etapa A (01/01/2027)

Os pedidos que estavam abertos entram num só: [pedido 260](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/260). O resultado da publicação fica no e2e_log, fluxo fecho-2-semanas-2027-01-01, passo A-fim.

Juntar (todos sem conflitos):
- [205](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/205), embaixador: migrações iguais às aplicadas a 21/12.
- [206](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/206), voz humana no WhatsApp: já estava no ar. Traz o acerto da limpeza e lavagem sem desconto a dobrar, autorizado pelo Danilo a 22/12 às 08:45 e já aplicado.
- [212](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/212), o toque da oferta repete a cada minuto: já aplicada e ligada.
- [222](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/222), ganho do dia: entra, porque só muda o que o ecrã soma e quando. Não muda quanto alguém ganha; acertos e pagamentos iguais. Já aplicada a 24/12.
- [235](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/235), melhoria da semana: só textos e skills.
- [238](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/238), 3 telas lentas do painel: já aplicada a 27/12.
- [256](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/256), Favor agendado chama à hora marcada: já aplicada a 01/01.

Fechar por ultrapassados:
- [214](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/214), Prédio: tudo o que traz já está na produção, em versão mais nova, e as 3 migrações foram aplicadas a 24/12.
- [215](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/215), aviso de atraso: a produção já só avisa depois do fim do horário escolhido, lido do pedido. A versão do 215 usava 2 horas fixas.

À parte: [229](https://github.com/nilofulfarotuga-hue/bora-app-cloud/pull/229), aviso de versão nova do iPhone, entrou no main. Falhava por falta de uma permissão.

Decisões minhas: as funções whatsapp-voz e redes-bora ficaram iguais às do servidor (tinham a chave nova de 24/12). O iPhone compila mas não vai para a Apple: a app não mudou desde a versão de 31/12 e um envio igual podia atrasar a revisão dela.

Para escrever no servidor: nada. Não apagar os ramos do 206 e do 24/12: as funções no ar leem o código desses commits.
Provas: 80 testes do WhatsApp (8 saltados), 26 de vendas, 4 das redes, prova do Favor em base em memória e skills sem erros.
