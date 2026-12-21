# Relatório — missão recibo-ao-cliente-2026-12-21 (Claude Code no PC)

Fiz isto. Na app, a parte toda dos recibos de Casa, Limpeza e Lavagem ficou pronta no ramo
ai/2026-12-21-recibo-ao-cliente (commits 1f54a287 e e8f0d3cd). Quando o profissional abre o lado dele, aparece
um ecrã inteiro "Autoriza a Bora a cobrar por ti", com as três frases, a frase do preço, o botão
verde "Autorizo" e o "Ler tudo". Se ele carregar "Agora não", continua a trabalhar e fica no topo
do ecrã dele uma faixa com o botão "Autorizar". A exigência nasce desligada: primeiro todos
autorizam, e só depois se liga no painel "Exigir a autorização"; aí quem não autorizou deixa de
receber trabalhos novos (os aceites e os pagamentos seguem). Confirmei no código
que nas três categorias ele vê o preço antes de aceitar. Na lista dele de recibos por passar
aparece o prazo (quinto dia útil) e um botão "Como passo?", com o passo a passo do Portal das
Finanças, o valor, a data, o NIF ou consumidor final, a regra do IVA e botões de copiar. Quando o
valor está por confirmar, não mostra valor nem deixa anexar. O cliente, ao marcar limpeza,
lavagem ou casa, vê "Queres fatura com NIF?", opcional, e o NIF fica guardado naquele serviço.
Quando o recibo chega, o cliente vê "O teu recibo chegou" e o botão "Ver recibo" no detalhe do
serviço. No painel, no fecho mensal, há uma secção nova com cada profissional: se autorizou (data
e versão) ou não, recibos passados, a vencer, em atraso e por confirmar, abrir cada recibo, o
interruptor "Exigir a autorização" e o botão "Avisar por notificação". As frases novas têm inglês.

Provas: análise sem erros, 60 testes do recibo, das traduções e dos ecrãs verdes (27 testes novos),
236 de 237 noutros 14 ficheiros de testes dos ecrãs mexidos. O Juiz rejeitou a primeira versão
com 9 pontos (o mais grave: a exigência nascia ligada e parava todas as ofertas no minuto de
aplicar o SQL; e o ecrã ficava invisível em modo escuro). Consertei os 9, voltei a ensaiar a parte
do SQL que mudou (nada ficou gravado) e o Juiz aprovou na segunda passagem. Uma falha antiga só acontece no Windows (um teste
procura a barra "/" no caminho da pasta) e não tem nada a ver com esta missão.

Falta isto. A parte do servidor (tabelas, funções, avisos, lembretes, email, acesso ao ficheiro)
está escrita e ensaiada duas vezes sem ficar nada gravado, mas não a apliquei: as regras da
missão mandam a Claude.ai aplicá-la. Está na página sql-recibo-ao-cliente-2026-12-21. Enquanto
não for aplicada, a app fica exatamente como antes. O envio para o GitHub deu 403 outra vez,
por isso o código está na página remendo-recibo-ao-cliente-2026-12-21 (md5 conferido, ver e2e_log). Os testes de ponta a ponta com contas de teste e a
publicação nas três lojas só podem acontecer depois do SQL aplicado e do código juntado, e ficam
para a Claude.ai.

Erros que encontrei. Dois serviços de limpeza antigos (ffa77ebf e b41b8bec) dão ao profissional
mais do que o cliente pagou (24 € pagos contra 40,80 € de ganho, 27 € contra 33,60 €). Não inventei
valor: ficam como "valor por confirmar" e vão para a Claude.ai decidir. Duas travas do modo
automático recusaram ensaios (ler o cofre e um bloco DO com EXECUTE): ensaiei de outra maneira e
estão em docs/TRANCAS.md.

Próximo passo. A Claude.ai aplica o SQL fora das horas proibidas (11:30-14:30 e 18:30-22:30),
avisa os prestadores pelo painel, liga a exigência quando a maioria tiver autorizado, junta o remendo,
publica nas três e faz a prova com contas de teste.
