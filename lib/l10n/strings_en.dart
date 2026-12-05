// GERADO por tool/l10n/gerar_dicionario.py — nao editar a mao.
// Para mudar uma traducao, edita tool/l10n/traducoes/*.json e corre:
//     python tool/l10n/gerar_dicionario.py --write
//
// Dicionario portugues -> ingles do app CLIENTE.
//
// A chave e o proprio texto em portugues que esta no ecra. Se uma entrada
// faltar, `String.tr` devolve a chave — ou seja, o portugues — e nunca uma
// chave tecnica a frente de quem esta a usar a app.
//
// NAO traduz nomes nem descricoes de produtos, lojas e restaurantes: esses
// vem da base de dados, escritos pelo parceiro, e nao sao texto da app.
//
// Nenhum algarismo, simbolo de moeda ou separador decimal foi alterado —
// so as palavras a volta.
library;

const Map<String, String> kStringsEn = <String, String>{
  // 05/12/2026 (nota-90-2026-12-05). À mão; os mesmos pares estão em
  // tool/l10n/traducoes/pt-en-49-nota-90.json.
  'Aprova na app MB WAY. Não precisas de voltar a carregar em nada aqui: assim que aprovares, o pedido segue sozinho.':
      'Approve it in the MB WAY app. You don\'t need to tap anything else here: as soon as you approve, your order goes ahead on its own.',
  'O MB WAY recusou o pedido para este número. Confirma se é o número que tens na app MB WAY e se o limite de compras da app chega para este valor.':
      'MB WAY declined the request for this number. Check that it is the number you use in the MB WAY app and that the app\'s purchase limit covers this amount.',
  'O pagamento foi recusado na app MB WAY.':
      'The payment was declined in the MB WAY app.',
  'Tens ainda {0} para aprovar': 'You still have {0} to approve',
  // nota-90 · B6 (avaliações que os clientes leem). Os mesmos pares estão em
  // tool/l10n/traducoes/pt-en-49-nota-90-b6.json.
  'Obrigado. A avaliação fica escondida até a nossa equipa a analisar.':
      'Thank you. The review stays hidden until our team has looked at it.',
  'Avaliações':
      'Reviews',
  'As avaliações estão a demorar a chegar. Verifica a ligação e tenta outra vez.':
      'The reviews are taking a while to load. Check your connection and try again.',
  'Não foi possível carregar as avaliações. Tenta outra vez.':
      'Couldn\'t load the reviews. Try again.',
  'As avaliações ainda não estão disponíveis.':
      'Reviews aren\'t available yet.',
  'Volta a tentar mais tarde.':
      'Try again later.',
  'Os pratos mais gostados':
      'Most liked dishes',
  'O que dizem os clientes':
      'What customers say',
  'Só avalia quem recebeu um pedido desta loja.':
      'Only people who received an order from this store can review it.',
  'Não foi possível carregar mais avaliações. Tenta outra vez.':
      'Couldn\'t load more reviews. Try again.',
  'Ver mais avaliações':
      'See more reviews',
  'Comida e produtos':
      'Food and products',
  'Ainda sem nota':
      'No rating yet',
  '1 avaliação':
      '1 review',
  '{0} avaliações':
      '{0} reviews',
  'Em resumo':
      'In short',
  'Resumo escrito por IA a partir das avaliações públicas.':
      'Summary written by AI from the public reviews.',
  'Resumo escrito por IA a partir das avaliações públicas, em {0}.':
      'Summary written by AI from the public reviews, on {0}.',
  '{0}% gostaram ({1})':
      '{0}% liked it ({1})',
  '{0} de 5 estrelas':
      '{0} out of 5 stars',
  'Resposta da loja':
      'Reply from the store',
  'Resposta da loja · {0}':
      'Reply from the store · {0}',
  'A tua avaliação':
      'Your review',
  'Avaliação falsa ou enganosa':
      'Fake or misleading review',
  'Publicidade ou spam':
      'Advertising or spam',
  'Mostra dados pessoais de alguém':
      'Shows someone\'s personal details',
  'Já fizeste muitas denúncias hoje. Tenta amanhã.':
      'You\'ve sent a lot of reports today. Try again tomorrow.',
  'Não podes denunciar a tua própria avaliação.':
      'You can\'t report your own review.',
  'Entra na tua conta para denunciar uma avaliação.':
      'Sign in to your account to report a review.',
  'Esta avaliação já não está disponível.':
      'This review is no longer available.',
  'As denúncias estão desligadas de momento.':
      'Reporting is switched off at the moment.',
  'A denúncia está a demorar a seguir. Verifica a ligação e tenta outra vez.':
      'The report is taking a while to send. Check your connection and try again.',
  'Não foi possível enviar a denúncia. Tenta outra vez.':
      'Couldn\'t send the report. Try again.',
  'Denunciar avaliação':
      'Report review',
  'Diz-nos o que está errado. A avaliação fica escondida até a nossa equipa a analisar.':
      'Tell us what\'s wrong. The review stays hidden until our team has looked at it.',
  'Queres dizer mais? (opcional)':
      'Anything to add? (optional)',
  'Enviar denúncia':
      'Send report',
  'Mais gostado':
      'Most liked',
  'Ver as avaliações de {0}':
      'See the reviews of {0}',
  'Ver avaliações da loja':
      'See the store\'s reviews',
  'Só podes votar nos pratos de um pedido que já recebeste.':
      'You can only vote on dishes from an order you\'ve already received.',
  'Este prato já não está no menu da loja.':
      'This dish is no longer on the store\'s menu.',
  'Entra na tua conta para votar nos pratos.':
      'Sign in to your account to vote on dishes.',
  'O voto está a demorar a seguir. Verifica a ligação e tenta outra vez.':
      'Your vote is taking a while to send. Check your connection and try again.',
  'Não foi possível gravar o teu voto. Tenta outra vez.':
      'Couldn\'t save your vote. Try again.',
  'Gostaste de cada prato?':
      'Did you like each dish?',
  'O teu polegar ajuda os outros clientes a escolher.':
      'Your thumbs help other customers choose.',
  'Gostei de {0}':
      'I liked {0}',
  'Não gostei de {0}':
      'I didn\'t like {0}',
  // fim nota-90-2026-12-05 (acrescentar as frases novas desta missão acima desta linha)
  // 27/11/2026 (loja-fechada-agendar-2026-11-27 — loja fechada deixa encher o
  // carrinho e marcar). À mão; os mesmos pares estão em
  // tool/l10n/traducoes/pt-en-43-loja-fechada-agendar.json.
  'Esta loja está fechada agora. Volta às {0}. Podes marcar o teu pedido para mais tarde ou para outro dia.':
      'This shop is closed right now. It\'s back at {0}. You can schedule your order for later or for another day.',
  'Esta loja está fechada agora. Podes marcar o teu pedido para outro dia.':
      'This shop is closed right now. You can schedule your order for another day.',
  'Esta loja está fechada agora. Abre hoje às {0} e fecha às {1}. Podes marcar o teu pedido para hoje ou para outro dia.':
      'This shop is closed right now. It opens today at {0} and closes at {1}. You can schedule your order for today or for another day.',
  'Esta loja está fechada agora. Abre amanhã às {0} e fecha às {1}. Podes marcar o teu pedido para amanhã ou para outro dia.':
      'This shop is closed right now. It opens tomorrow at {0} and closes at {1}. You can schedule your order for tomorrow or for another day.',
  'Esta loja está fechada agora. Abre {0} às {1} e fecha às {2}. Podes marcar o teu pedido para {0} ou para outro dia.':
      'This shop is closed right now. It opens {0} at {1} and closes at {2}. You can schedule your order for {0} or for another day.',
  '{0} Volta ao carrinho e marca o pedido para quando a loja abrir.':
      '{0} Go back to the cart and schedule the order for when the shop opens.',
  '{0} Tenta quando abrir.': '{0} Try again when it opens.',
  'A loja está fechada agora.': 'The shop is closed right now.',
  // 24/11/2026 (limpeza-cancelamento-app-2026-11-24 — só se paga a deslocação
  // com a profissional a caminho). À mão; os mesmos pares estão em
  // tool/l10n/traducoes/pt-en-42-limpeza-cancelamento-deslocacao.json.
  'Cancelamento grátis: a profissional ainda não começou {0} minutos depois da hora marcada.':
      'Free cancellation: the cleaner still hasn\'t started {0} minutes after the booked time.',
  'Cancelamento grátis: a profissional ainda não está a caminho.':
      'Free cancellation: the cleaner is not on the way yet.',
  '{0} profissionais já estão a caminho.': '{0} cleaners are already on the way.',
  'A profissional já está a caminho.': 'The cleaner is already on the way.',
  'Se cancelares agora, pagas só a deslocação: {0}.':
      'If you cancel now, you only pay the travel fee: {0}.',
  'O resto ({0}) volta para o teu cartão ou MB WAY.':
      'The rest ({0}) goes back to your card or MB WAY.',
  'Limpeza cancelada. Taxa de deslocação: {0}.':
      'Cleaning cancelled. Travel fee: {0}.',
  'Limpeza cancelada, sem custos.': 'Cleaning cancelled, no charge.',
  'Taxa de deslocação (a profissional já estava a caminho): {0}':
      'Travel fee (the cleaner was already on the way): {0}',
  'Cancelamento grátis enquanto a profissional não estiver a caminho. Se já estiver a caminho, pagas só a deslocação dela (a partir de {0}).':
      'Free cancellation while the cleaner is not on the way. If she is already on the way, you only pay her travel fee (from {0}).',
  // 17/11/2026 (noite-farmacia-17-11, 3.1 — janela do MB WAY pergunta antes de cancelar).
  // À mão; os mesmos pares estão em tool/l10n/traducoes/pt-en-41-mbway-espera.json.
  'Cancelar o pagamento?': 'Cancel the payment?',
  'Se já aprovaste na app MB WAY, espera mais um pouco: o pedido confirma sozinho. Se cancelares, o pedido é cancelado e o pagamento no MB WAY deixa de valer.':
      'If you already approved it in the MB WAY app, wait a little longer: the order confirms by itself. If you cancel, the order is cancelled and the MB WAY payment stops being valid.',
  'Continuar à espera': 'Keep waiting',
  'Cancelar pagamento': 'Cancel payment',
  // 16/11/2026 (dinheiro-dividido-16-11 — limite do dinheiro dito com clareza).
  // À mão; os mesmos pares estão em tool/l10n/traducoes/pt-en-40-dinheiro-dividido.json.
  'Pagamento em dinheiro só até {0}. Este pedido fica em {1} €. Paga com MB Way ou cartão.':
      'Cash payment only up to {0}. This order comes to {1} €. Pay with MB Way or card.',
  'Pagamento em dinheiro só até {0}. Paga com MB Way ou cartão.':
      'Cash payment only up to {0}. Pay with MB Way or card.',
  'Compra acima de {0}': 'Purchase over {0}',
  'Pagamento em dinheiro só até {0}. Como a compra passa esse valor, eu passo primeiro em tua casa para levantar o dinheiro. Fica mais seguro para os dois 🙂\n\nVais pagar mais €2 pela paragem.':
      'Cash payment only up to {0}. As the purchase goes over that amount, I will stop by your home first to pick up the cash. It is safer for both of us 🙂\n\nYou will pay €2 more for the stop.',
  // 15/11/2026 (fechar-tudo-15-11 — o parceiro rejeita uma reserva paga e a Bora
  // devolve o pré-pagamento): só se diz ao parceiro o que aconteceu de facto.
  // À mão; os mesmos pares estão em tool/l10n/traducoes/pt-en-39-reserva-recusa-reembolso.json.
  'Ao rejeitar, o cliente é avisado e a Bora devolve-lhe os {0} do pré-pagamento.':
      'If you reject it, the customer is notified and Bora refunds their {0} prepayment.',
  'Ao rejeitar, o cliente é avisado.': 'If you reject it, the customer is notified.',
  'Reserva rejeitada. O cliente foi avisado e a devolução de {0} já foi pedida.':
      'Reservation rejected. The customer was notified and the {0} refund has been requested.',
  'Reserva rejeitada. A devolução de {0} ao cliente já tinha sido feita.':
      'Reservation rejected. The {0} refund to the customer had already been made.',
  'Reserva rejeitada. O cliente foi avisado.':
      'Reservation rejected. The customer was notified.',
  'Reserva rejeitada. O cliente foi avisado e a equipa Bora trata da devolução.':
      'Reservation rejected. The customer was notified and the Bora team will handle the refund.',
  'Esta parte ainda não está instalada; tenta mais tarde ou fala com a equipa Bora.':
      'This part is not installed yet; try again later or talk to the Bora team.',
  'Esta reserva já foi decidida. Atualiza a lista.':
      'This reservation has already been decided. Refresh the list.',
  'Não tens acesso a esta reserva.': 'You do not have access to this reservation.',
  'Reserva não encontrada.': 'Reservation not found.',
  'Não foi possível concluir. Atualiza a lista e tenta de novo.':
      'Could not finish. Refresh the list and try again.',
  // 15/11/2026 (fechar-tudo-15-11, ponto E — Loja Online dentro da app, caixa 10):
  // categoria dos produtos da loja Shopify da Bora, enviados pelo correio. À mão.
  'Loja Online': 'Online Store',
  'Novidade da semana': 'New this week',
  'Produtos da nossa loja, enviados pelo correio para a tua casa.':
      'Products from our store, shipped by mail to your home.',
  'A Loja Online da Bora está quase pronta. Volta em breve.':
      'The Bora Online Store is almost ready. Come back soon.',
  'Não foi possível carregar a loja. Tenta outra vez.':
      'We could not load the store. Try again.',
  'Ainda não há produtos nesta loja.': 'There are no products in this store yet.',
  'Enviado pelo correio': 'Shipped by mail',
  'Os mais vendidos primeiro': 'Best sellers first',
  'Todos': 'All',
  'As tuas moradas': 'Your addresses',
  'O pagamento foi recusado. Não te foi cobrado nada. Tenta outra vez ou escolhe outro método.':
      'The payment was declined. You were not charged. Try again or choose another method.',
  'Tens pagamentos à espera. Espera uns minutos e tenta outra vez.':
      'You have payments pending. Wait a few minutes and try again.',
  '{0} a {1} dias úteis': '{0} to {1} working days',
  '{0} dias úteis': '{0} working days',
  'Chega pelo correio em 1 dia útil': 'Arrives by mail in 1 working day',
  'Chega pelo correio em {0} dias úteis': 'Arrives by mail in {0} working days',
  'Chega pelo correio em {0} a {1} dias úteis':
      'Arrives by mail in {0} to {1} working days',
  'Preço final, com IVA e envio incluídos': 'Final price, VAT and shipping included',
  'Sobre este produto': 'About this product',
  'Sem fotografia': 'No photo',
  'Encomendar': 'Order',
  'Os pagamentos desta loja abrem em breve.': 'Payments for this store open soon.',
  'Produto': 'Product',
  // 15/11/2026 (app-15-11, conversas ao vivo): aviso no chat do Amigo quando a
  // Equipa Bora assumiu a conversa e o servidor não mandou texto. À mão.
  'A Equipa Bora está a acompanhar esta conversa.':
      'The Bora team is following this conversation.',
  // 15/11/2026 (app-15-11): frase do Editar perfil da missão manha-15-11 (bloco B2)
  // que ficou sem inglês e chumbava test/l10n_cobertura_test.dart. À mão.
  'Para mudar o nome, fala com o suporte': 'To change your name, contact support',
  // 15/11/2026 (fechar-app-15-11, revisão achados 1, 4, 6 e 17): MB WAY que
  // falha no checkout — motivo, carrinho que fica e pedido anterior. À mão.
  'O teu carrinho continua aqui: tenta outra vez ou escolhe outro meio de pagamento. Se o pedido antigo ainda aparecer na app MB WAY, recusa-o lá.':
      'Your cart is still here: try again or choose another payment method. If the old request still shows in the MB WAY app, decline it there.',
  'O MB WAY não está disponível de momento. O teu carrinho continua aqui: escolhe outro meio de pagamento.':
      'MB WAY is not available right now. Your cart is still here: choose another payment method.',
  'O pagamento MB WAY não foi confirmado: foi cancelado, recusado na app MB WAY ou passou o tempo.':
      'The MB WAY payment was not confirmed: it was cancelled, declined in the MB WAY app or the time ran out.',
  'Não há ligação à internet para pedir o pagamento MB WAY.':
      'There is no internet connection to request the MB WAY payment.',
  'A tua sessão terminou. Entra outra vez na tua conta para pagar com MB WAY.':
      'Your session has ended. Sign in to your account again to pay with MB WAY.',
  'O MB WAY só aceita pagamentos a partir de 0,50 €.':
      'MB WAY only accepts payments from 0,50 €.',
  'Este pedido já não estava à espera de pagamento, por isso o MB WAY não foi pedido outra vez.':
      'This order was no longer waiting for payment, so MB WAY was not requested again.',
  'Esse número de telemóvel não foi aceite pelo MB WAY. Confirma se é o número que tens na app MB WAY.':
      'MB WAY did not accept that mobile number. Check that it is the number you have in the MB WAY app.',
  'Não encontrámos o pedido para pedir o pagamento MB WAY.':
      'We could not find the order to request the MB WAY payment.',
  'O MB WAY não aceitou o pedido de pagamento neste momento.':
      'MB WAY did not accept the payment request right now.',
  'Não foi possível pedir o pagamento MB WAY.':
      'The MB WAY payment could not be requested.',
  'O pagamento MB WAY do teu pedido anterior entrou. Abrimos os teus pedidos.':
      'The MB WAY payment for your previous order went through. We opened your orders.',
  'O teu pedido MB WAY anterior ainda está ativo. Abrimos os teus pedidos.':
      'Your previous MB WAY order is still active. We opened your orders.',
  'Não conseguimos confirmar o teu pedido MB WAY anterior. Verifica a ligação e tenta de novo.':
      'We could not check your previous MB WAY order. Check your connection and try again.',
  'O pagamento MB WAY não avançou':
      'The MB WAY payment did not go through',
  'Escolher outro meio':
      'Choose another method',
  'Pagamento MB WAY confirmado. O teu pedido foi criado.':
      'MB WAY payment confirmed. Your order has been created.',
  'Aguarda a confirmação no MB WAY':
      'Waiting for confirmation in MB WAY',
  'Enviámos um pedido de {0} € para o teu telemóvel.\nAbre a app MB WAY e confirma.':
      'We sent a request for €{0} to your phone.\nOpen the MB WAY app and confirm.',
  // 11/11/2026 Editar perfil do cliente (nome e telemóvel; o email não muda). À mão.
  'Editar perfil':
      'Edit profile',
  'Perfil atualizado.':
      'Profile updated.',
  'O email é o teu acesso e não se altera.':
      'Your email is how you sign in and cannot be changed.',
  'O nome tem de ter entre 2 e 60 caracteres.':
      'Your name must be between 2 and 60 characters.',
  'Escreve o teu nome com letras.':
      'Write your name using letters.',
  'Telemóvel inválido. Usa 9 dígitos a começar por 9 (ex.: 912345678).':
      'Invalid mobile number. Use 9 digits starting with 9 (e.g. 912345678).',
  'A tua sessão terminou. Entra outra vez na tua conta.':
      'Your session has ended. Please sign in to your account again.',
  'Cria uma conta para poderes guardar os teus dados.':
      'Create an account to save your details.',
  'Já mudaste os teus dados muitas vezes hoje. Tenta amanhã ou fala com o Suporte.':
      'You have changed your details too many times today. Try again tomorrow or contact Support.',
  'A ligação está lenta. Verifica a internet e tenta de novo.':
      'The connection is slow. Check your internet and try again.',
  'Não foi possível guardar. Verifica a ligação e tenta de novo.':
      'Could not save. Check your connection and try again.',
  'Conta não encontrada.':
      'Account not found.',
  // 11/11/2026 Amigo: botão Voltar bem visível, etiqueta "assistente virtual" no cabeçalho e saudação
  // de reserva sem o aviso de IA na fala. À mão.
  'assistente virtual':
      'virtual assistant',
  'Olá! Sou o Amigo Bora. Fala comigo: estou aqui para o que precisares.':
      "Hi! I'm Amigo Bora. Talk to me: I'm here for whatever you need.",
  'Voltar ao ecrã anterior':
      'Back to the previous screen',
  // 10/11/2026 (fechar-tudo, bloco G): check-in a fundo — caminho, festa, perdão e lembrete. À mão.
  'Prémio':
      'Prize',
  'Hoje chegas a {0}!':
      'Today you reach {0}!',
  'Falta 1 dia para {0}':
      '1 day to go for {0}',
  'Faltam {0} dias para {1}':
      '{0} days to go for {1}',
  'Vale {0}':
      'Worth {0}',
  'vale {0}':
      'worth {0}',
  'Falta 1 pedido para desbloquear. O prémio fica guardado e abre sozinho quando fizeres um pedido.':
      '1 order left to unlock. The prize stays saved and unlocks by itself when you place an order.',
  'Quero este':
      'I want this one',
  'A escada dos prémios volta ao dia 1':
      'The prize ladder goes back to day 1',
  'Continuar para o próximo':
      'Go for the next one',
  '{0} amanhã':
      '{0} tomorrow',
  '{0} daqui a {1} dias':
      '{0} in {1} days',
  'Lembrete diário':
      'Daily reminder',
  'Um aviso por dia, só enquanto vens fazer o check-in.':
      'One reminder a day, only while you keep checking in.',
  'Um aviso por dia, por volta das {0}h, só enquanto vens fazer o check-in.':
      'One reminder a day, around {0}h, only while you keep checking in.',
  'Ontem não deu, mas o teu perdão deste mês guarda a sequência. Faz o check-in de hoje!':
      "You missed yesterday, but this month's pardon keeps your streak. Check in today!",
  'Usámos o teu perdão deste mês: a tua sequência continua.':
      "We used this month's pardon: your streak continues.",
  'OK':
      'OK',
  'O teu caminho':
      'Your path',
  'A melhor sugestão para ti':
      'Best pick for you',
  'Ainda não tens prémios. Faz o check-in todos os dias: no dia {0} ganhas o primeiro.':
      "No prizes yet. Check in every day: on day {0} you win the first one.",
  // 10/11/2026: pagar-na-loja — estafeta paga à loja parceira na recolha
  // (tool/l10n/traducoes/pt-en-26-pagar-na-loja.json). Acrescentado à mão.
  'Pagas {0} na loja · Cobras {1}': 'You pay {0} at the store · You collect {1}',
  'Já pago — não pagas nem cobras nada': 'Already paid — you neither pay nor collect anything',
  'Fazes a compra': 'You do the shopping',
  'PAGA {0} À LOJA': 'PAY {0} TO THE STORE',
  'Preço de balcão. É só isto que pagas. Depois cobras ao cliente.': 'Counter price. This is all you pay. Then you collect from the customer.',
  'JÁ ESTÁ PAGO — não pagas nada na loja': 'ALREADY PAID — you pay nothing at the store',
  'TENS DE FAZER A COMPRA': 'YOU HAVE TO DO THE SHOPPING',
  'Total a pagar na caixa: {0}': 'Total to pay at the till: {0}',
  'Valor estimado: {0}': 'Estimated amount: {0}',
  'Paga na caixa e tira foto do talão.': 'Pay at the till and take a photo of the receipt.',
  'Paga na caixa e tira foto do talão. Valor estimado: {0}': 'Pay at the till and take a photo of the receipt. Estimated amount: {0}',
  'COBRA {0} AO CLIENTE': 'COLLECT {0} FROM THE CUSTOMER',
  'inclui +{0} de dívida anterior': 'includes +{0} of previous debt',
  'JÁ ESTÁ PAGO — não cobres nada': 'ALREADY PAID — do not collect anything',
  'Pagaste {0} à loja na recolha': 'You paid {0} to the store at pickup',
  'Recebeste {0} em mão do estafeta na recolha.': 'You received {0} in cash from the courier at pickup.',
  'O estafeta paga-te {0} em dinheiro quando vier buscar o pedido.': 'The courier pays you {0} in cash when picking up the order.',
  'Já pago pela app — não cobres nada ao estafeta. Recebes no fecho semanal.': 'Already paid in the app — do not charge the courier. You get paid in the weekly settlement.',
  'Recebido em mão na recolha: {0} (já descontado)': 'Received in cash at pickup: {0} (already deducted)',
  // Embalagem da loja (23/11/2026).
  'Embalagem': 'Packaging',
  'Embalagem (é da loja)': 'Packaging (goes to the store)',
  'Embalagem (é da loja): {0}': 'Packaging (goes to the store): {0}',
  'Recebido em mão na recolha (o estafeta pagou-te)': 'Received in cash at pickup (the courier paid you)',
  // 09/11/2026: depósito Volta (latas e garrafas). Acrescentado à mão.
  '+{0} depósito Volta': '+{0} Volta deposit',
  '+{0} depósito Volta ({1} embalagens)': '+{0} Volta deposit ({1} containers)',
  'Depósito Volta': 'Volta deposit',
  'Depósito Volta (1 embalagem)': 'Volta deposit (1 container)',
  'Depósito Volta ({0} embalagens)': 'Volta deposit ({0} containers)',
  // 09/11/2026 (pendencias, bloco E): entrar com Google / Apple. À mão.
  'ou': 'or',
  'Continuar com a Apple': 'Continue with Apple',
  'Não foi possível abrir a página para entrar. Tenta outra vez.':
      'Could not open the sign-in page. Please try again.',
  // 09/11/2026 (m11): cartão e MB Way na Casa. Acrescentado à mão.
  'Este valor é baixo demais para cartão ou MB Way. Paga em dinheiro.':
      'This amount is too low for card or MB Way. Pay in cash.',
  'O cliente pagou na app: valores extra ainda não dão neste pedido. Combina um pedido novo.':
      'The client paid in the app: extra amounts are not available on this order yet. Arrange a new order.',
  'Cartão — só na app do telemóvel': 'Card — only in the mobile app',
  'O cartão só dá na app do telemóvel. Aqui, paga com MB Way.':
      'Card only works in the mobile app. Here, pay with MB Way.',
  'Pagamento feito. Já estamos a procurar o profissional.':
      'Payment done. We are already looking for the professional.',
  'Orçamento aceite e pago. O profissional já foi avisado.':
      'Quote accepted and paid. The professional has been notified.',
  'Orçamento aceite. Falta o pagamento: toca em "Pagar agora".':
      'Quote accepted. Payment is missing: tap "Pay now".',
  'O pedido só segue para os profissionais depois de pago. Se não pagares em 30 minutos, cai sozinho e não pagas nada.':
      'The request only goes to professionals once paid. If you do not pay within 30 minutes, it is cancelled and you pay nothing.',
  'Enviámos um pedido de {0} para o teu MB WAY. Aprova-o para confirmar o serviço.':
      'We sent a request of {0} to your MB WAY. Approve it to confirm the service.',
  // 09/11/2026 (m11 adendo 4): o botão do som do Amigo.
  'Som': 'Sound',
  'Sem som': 'Muted',
  'Sem voz': 'No voice',
  'Toca para ouvir': 'Tap to hear',
  'Este aparelho não tem voz de Portugal: o Amigo fala por legenda.': "This device has no Portugal Portuguese voice: Amigo speaks with captions.",
  // 09/11/2026 (missão m11, adendo 2): pesquisa sem resultado → "Pede ao Amigo".
  // Acrescentado a mão.
  'Não encontrei "{0}" aqui.': 'I couldn\'t find "{0}" here.',
  'Não encontrei "{0}".': 'I couldn\'t find "{0}".',
  'O Amigo procura noutras lojas ou trata disso num Favor.':
      'Amigo can look in other shops or sort it out with a Favour.',
  'Pede ao Amigo': 'Ask Amigo',
  'Não encontrei "{0}" em {1}. Procura noutras lojas ou propõe-me um Favor.':
      'I couldn\'t find "{0}" at {1}. Look in other shops or suggest a Favour.',
  'Não encontrei "{0}" na Bora. Procura noutras lojas ou propõe-me um Favor.':
      'I couldn\'t find "{0}" on Bora. Look in other shops or suggest a Favour.',
  // 18/11/2026 (farmacia-peca-aqui): na farmácia parceira, pedir à farmácia primeiro.
  'Pedir à {0}': 'Ask {0}',
  'A farmácia confirma se tem e o preço. Só pagas depois de confirmar.':
      'The pharmacy confirms if it has it and the price. You only pay after you confirm.',
  'Não encontrei "{0}" na {1}. Ajuda-me a pedir à farmácia ou diz-me onde mais há.':
      'I couldn\'t find "{0}" at {1}. Help me ask the pharmacy or tell me where else it\'s sold.',
  // 09/11/2026 (missão m11-amigo-rosto): o rosto do Amigo — ecrã, home e mosaico.
  'A ouvir… toca para enviar': 'Listening… tap to send',
  'Amigo': 'Amigo',
  'Amigo para o que quiseres: comida, mercado, Favores, limpeza e dúvidas.': 'Your friend for anything: food, groceries, Favours, cleaning and questions.',
  'Conversa, comida, mercado, Favores… o que quiseres.': 'Chat, food, groceries, Favours… whatever you need.',
  'Desligar o som': 'Turn sound off',
  'Escreve ao Amigo…': 'Write to Amigo…',
  'Escrever': 'Write',
  'Estou a ouvir…': "I'm listening…",
  'Fala comigo': 'Talk to me',
  'Hum… deixa-me ver.': 'Hmm… let me see.',
  'Ligar o som': 'Turn sound on',
  'Olá! Sou o Amigo. Fala comigo: estou aqui para o que precisares.': "Hi! I'm Amigo. Talk to me: I'm here for whatever you need.",
  'Sou uma inteligência artificial (IA) do Bora, não uma pessoa.': "I'm an artificial intelligence (AI) from Bora, not a person.",
  'Parar de ouvir e enviar': 'Stop listening and send',
  'Sou o Amigo. Fala comigo': "I'm Amigo. Talk to me",
  'Tu: {0}': 'You: {0}',
  'Ver conversa': 'See chat',
  // 08/11/2026 (m1-dinheiro-favores): aprovacao do preco do Favor pelo
  // cliente (cartao do pedido) e aviso no formulario do Favor
  // (tool/l10n/traducoes/pt-en-38-favor-aprovacao-cliente.json). Acrescentado a mao.
  'Aprova o preço do teu Favor':
      'Approve the price of your errand',
  'O estafeta está na loja: o total é {0} (podia comprar até {1}).':
      'The courier is at the shop: the total is {0} (they could spend up to {1}).',
  'Foto da etiqueta':
      'Photo of the price tag',
  'Tens {0} para responder.':
      'You have {0} to answer.',
  'O tempo acabou — o estafeta pode comprar só até {0} ou cancelar.':
      'Time is up — the courier can buy only up to {0} or cancel.',
  'Aprovar {0}':
      'Approve {0}',
  'Comprar só até {0}':
      'Buy only up to {0}',
  'Cancelar Favor':
      'Cancel errand',
  'Cancelar o Favor?':
      'Cancel the errand?',
  'O estafeta não compra nada e pedimos ao suporte para fechar o teu Favor.':
      'The courier will not buy anything and we will ask support to close your errand.',
  'Aprovado. Se pagaste por MB Way, aprova também o pedido que chega à app MB Way.':
      'Approved. If you paid with MB Way, also approve the request that arrives in the MB Way app.',
  'Aprovado. O estafeta já pode comprar.':
      'Approved. The courier can buy now.',
  'Combinado: o estafeta compra só até {0}.':
      'Agreed: the courier will buy only up to {0}.',
  'Pedimos o cancelamento do teu Favor. O suporte vai fechar o pedido.':
      'We have asked to cancel your errand. Support will close the order.',
  'Este pedido de aprovação já foi respondido.':
      'This approval request has already been answered.',
  'Este Favor já terminou.':
      'This errand has already ended.',
  'Não foi possível responder. Tenta outra vez.':
      'Could not send your answer. Try again.',
  'Fica atento ao telemóvel: se o preço na loja for diferente, o estafeta vai pedir a tua aprovação e tens 3 minutos para responder.':
      'Keep an eye on your phone: if the price at the shop is different, the courier will ask for your approval and you will have 3 minutes to answer.',
  // M10 b2-limpeza (09/11/2026): "Parar a série toda" devolve à Carteira Bora
  // (ordem do Danilo de 08/11; antes voltava ao cartão/MB Way). Acrescentado a mao.
  'Devolvemos {0} à tua Carteira Bora, podes usar já.':
      'We are returning {0} to your Bora Wallet, you can use it right away.',
  'Recorrência cancelada. Devolvemos {0} à tua Carteira Bora, podes usar já.':
      'Recurrence cancelled. We returned {0} to your Bora Wallet, you can use it right away.',
  // 02/11/2026 (zerar B3): diferença de peso cobrada no cartão.
  'A diferença foi cobrada no cartão com que pagaste.':
      'The difference was charged to the card you paid with.',
  'A diferença vai ser cobrada no cartão com que pagaste.':
      'The difference will be charged to the card you paid with.',
  // 01/11/2026 (app-fechar B1, Casa): erros do profissional (C9), acerto da
  // semana (C8) e aviso sem horarios (C10)
  // (tool/l10n/traducoes/pt-en-37-casa-fecho-b1.json). Acrescentado a mao.
  'Esta oferta já expirou. Fica atento às próximas.':
      'This offer has already expired. Keep an eye out for the next ones.',
  'Já tens outro trabalho marcado a essa hora.':
      'You already have another job booked at that time.',
  'O cliente ainda não respondeu ao valor extra. Espera pela resposta.':
      'The customer has not answered the extra amount yet. Wait for the reply.',
  'Este ofício ainda não foi aprovado pela equipa Bora.':
      'This trade has not been approved by the Bora team yet.',
  'Este ofício não existe ou já não está disponível.':
      'This trade does not exist or is no longer available.',
  'Escreve um preço válido, maior do que zero.':
      'Enter a valid price, greater than zero.',
  'Escreve o motivo antes de enviar.':
      'Write the reason before sending.',
  'A tua conta está bloqueada. Fala com o suporte do Bora.':
      'Your account is blocked. Talk to Bora support.',
  'Falta o teu nome.':
      'Your name is missing.',
  'A tua conta ainda não tem este papel ativo. Fala com o suporte do Bora.':
      'Your account does not have this role active yet. Talk to Bora support.',
  'O NIF não é válido. Confirma os 9 dígitos.':
      'The tax number (NIF) is not valid. Check the 9 digits.',
  'O IBAN não é válido. Confirma que começa por PT50 e tem 25 caracteres.':
      'The IBAN is not valid. Check that it starts with PT50 and has 25 characters.',
  'Tens de ter pelo menos 18 anos para trabalhar no Bora.':
      'You must be at least 18 years old to work with Bora.',
  'Este tipo de foto ou documento não é aceite aqui.':
      'This type of photo or document is not accepted here.',
  'Não foi possível guardar a imagem. Tenta outra vez.':
      'The image could not be saved. Try again.',
  'Já deixaste a tua avaliação.':
      'You have already left your rating.',
  'Este orçamento já expirou.':
      'This quote has already expired.',
  'A pagar ao Bora':
      'To pay Bora',
  'nada a acertar':
      'nothing to settle',
  'Sem horários não recebes trabalhos. Define os teus horários.':
      'Without working hours you will not get jobs. Set your hours.',
  'Definir horários':
      'Set hours',
  'Vê o pedido e orça.':
      'See the request and send a quote.',
  // 01/11/2026 (app-fechar B5/B2): serie de limpeza (so esta / parar a serie,
  // proxima data) e diferenca do peso ao quilo
  // (tool/l10n/traducoes/pt-en-36-serie-limpeza-peso.json). Acrescentado a mao.
  'Cancelas só esta limpeza. A série continua na próxima data.':
      'You are cancelling only this cleaning. The series continues on the next date.',
  'Parar a série toda':
      'Stop the whole series',
  'Não se marcam mais limpezas desta série. As já marcadas para daqui a mais de 24 h são canceladas; as das próximas 24 h mantêm-se.':
      'No more cleanings will be booked in this series. Those already booked more than 24 h from now are cancelled; those in the next 24 h stay.',
  'Série parada':
      'Series stopped',
  '{0} · próxima: {1}':
      '{0} · next: {1}',
  'Semanal':
      'Weekly',
  'Quinzenal':
      'Every two weeks',
  'Diferença: {0}':
      'Difference: {0}',
  'Pagas o valor final ao estafeta na entrega.':
      'You pay the final amount to the courier on delivery.',
  'O peso real saiu mais caro; a diferença fica por conta do Bora.':
      'The real weight came out more expensive; Bora covers the difference.',
  'Saiu mais barato: a diferença vai para a tua carteira Bora no fim.':
      'It came out cheaper: the difference goes to your Bora wallet at the end.',
  // 01/11/2026 (app-fechar B6, assistente): varias fotos e cartao de comparacao
  // com a Glovo/Uber. Acrescentado a mao.
  'outra app': 'the other app',
  'Na {0} deu {1}; no Bora, {3} dá {2} — fica igual.':
      'On {0} it came to {1}; on Bora, {3} comes to {2} — the same.',
  'Na {0} deu {1}; no Bora, {3} dá {2} — mais barato {4}.':
      'On {0} it came to {1}; on Bora, {3} comes to {2} — {4} cheaper.',
  'Na {0} deu {1}; no Bora, {3} dá {2} — desta vez a {0} fica {4} mais barata.':
      'On {0} it came to {1}; on Bora, {3} comes to {2} — this time {0} is {4} cheaper.',
  'Comparação com a {0}': 'Comparison with {0}',
  'Total na {0} (do print)': 'Total on {0} (from the screenshot)',
  'Total no Bora · {0}': 'Total on Bora · {0}',
  '{0} não tem: {1}': '{0} doesn\'t have: {1}',
  'No Bora já conta a entrega e as taxas; o total da {0} é o que estava escrito no print.':
      'On Bora, delivery and fees are already included; the {0} total is what was written in the screenshot.',
  'Escolher da galeria (até {0} fotos)': 'Choose from gallery (up to {0} photos)',
  'Mando só as primeiras {0} fotos.': 'I\'ll only send the first {0} photos.',
  // 31/10/2026 (fecho-pendentes, peso variavel): produtos ao quilo dos mercados nao-parceiros
  // (tool/l10n/traducoes/pt-en-34-peso-variavel.json). Acrescentado a mao.
  'Preço aproximado · o valor final depende do peso':
      'Approximate price · the final amount depends on the weight',
  'Preço aproximado':
      'Approximate price',
  'Ajustado ao peso: {0}':
      'Adjusted to weight: {0}',
  // 31/10/2026 (fecho-pendentes, limpeza): 5 min sem taxa depois de marcar
  // (tool/l10n/traducoes/pt-en-35-limpeza-sem-taxa.json). Acrescentado a mao.
  'Cancelamento sem taxa: marcaste há menos de {0} minutos.':
      'No fee to cancel: you booked less than {0} minutes ago.',
  // 31/10/2026 (casa-manutencao, retoma-geral-2026-10-31): app cliente e profissional da Casa
  // (tool/l10n/traducoes/pt-en-31..33-casa-*.json). Acrescentado a mao: o gerador com --write
  // apaga entradas que so existem aqui.
  '1 móvel':
      '1 piece of furniture',
  'A Casa está temporariamente indisponível. Tenta mais tarde.':
      'Home services are temporarily unavailable. Try again later.',
  'A câmara não respondeu. Tenta outra vez ou escolhe da galeria.':
      'The camera did not respond. Try again or choose from the gallery.',
  'A garantia deste trabalho já terminou.':
      'The guarantee for this job has ended.',
  'A mensagem está vazia ou é demasiado comprida.':
      'The message is empty or too long.',
  'A tua avaliação: {0} de 5':
      'Your rating: {0} out of 5',
  'Aceitar com obrigação de pagar':
      'Accept with obligation to pay',
  'Aceitar este orçamento':
      'Accept this quote',
  'Aceitar mais {0}?':
      'Accept {0} more?',
  'Aceitar o orçamento de {0}':
      'Accept the {0} quote',
  'Aceite':
      'Accepted',
  'Acima de {0} só cartão ou MB Way, que chegam brevemente. Por agora, reduz a quantidade ou divide em dois pedidos.':
      'Above {0} only card or MB Way, which are coming soon. For now, lower the quantity or split it into two requests.',
  'Acima de {0} só cartão ou MB Way.':
      'Above {0} only card or MB Way.',
  'Ainda não chegou nenhum orçamento. Avisamos-te assim que chegar — até {0} profissionais podem responder.':
      'No quotes yet. We will let you know as soon as one arrives — up to {0} professionals can reply.',
  'Ainda não há trabalhos disponíveis. Volta daqui a pouco.':
      'No jobs available yet. Come back in a little while.',
  'Ainda sem fotos. Uma foto ajuda o profissional a vir preparado.':
      'No photos yet. A photo helps the professional come prepared.',
  'Ainda sem mensagens. Combina aqui os pormenores do trabalho.':
      'No messages yet. Sort out the details of the job here.',
  'Algo correu mal? Pedir para refazer':
      'Something went wrong? Ask for it to be redone',
  'Algo correu mal? Pedir para refazer (garantia até {0})':
      'Something went wrong? Ask for it to be redone (guarantee until {0})',
  'Antes':
      'Before',
  'As mensagens e o telefone aparecem quando o trabalho estiver aceite e pago.':
      'Messages and the phone number appear once the job is accepted and paid.',
  'As mensagens só abrem depois de o trabalho estar aceite e pago.':
      'Messages only open once the job is accepted and paid.',
  'As tuas fotos':
      'Your photos',
  'Avaliar o profissional':
      'Rate the professional',
  'Brevemente':
      'Coming soon',
  'Cancelamento: grátis até {0} h antes · 50% entre {0} h e {1} h · 100% a menos de {1} h.':
      'Cancellation: free up to {0} h before · 50% between {0} h and {1} h · 100% under {1} h.',
  'Cancelar o pedido?':
      'Cancel the request?',
  'Cartão e MB Way chegam brevemente. Por agora, paga em dinheiro.':
      'Card and MB Way are coming soon. For now, pay in cash.',
  'Cartão — brevemente':
      'Card — coming soon',
  'Certificado DGEG':
      'DGEG certified',
  'Certificado IMPIC':
      'IMPIC certified',
  'Com fotos os profissionais dão um preço mais certo.':
      'With photos, professionals give a more accurate price.',
  'Com seguro':
      'Insured',
  'Como correu o trabalho?':
      'How did the job go?',
  'Como falta pouco tempo, cancelar custa {0}.':
      'As it is close to the time, cancelling costs {0}.',
  'Como já está muito perto da hora, cancelar custa o valor total: {0}.':
      'As it is very close to the time, cancelling costs the full amount: {0}.',
  'Concluído':
      'Done',
  'Concluído — confirma':
      'Done — please confirm',
  'Confirma depois de ver o trabalho. Se algo não estiver bem, pede para refazer.':
      'Confirm after checking the work. If something is not right, ask for it to be redone.',
  'Confirmado por ti':
      'Confirmed by you',
  'Confirmar que está tudo bem':
      'Confirm everything is fine',
  'Conta em poucas palavras o que é preciso fazer — ajuda os profissionais a dar o preço certo.':
      'Tell us in a few words what needs doing — it helps professionals give the right price.',
  'Depois':
      'After',
  'Descreve o trabalho':
      'Describe the job',
  'Dia e hora':
      'Day and time',
  'Dinheiro — só até {0}':
      'Cash — only up to {0}',
  'Diz o que ficou mal. O profissional volta sem custo dentro da garantia, e a equipa do Bora acompanha.':
      'Tell us what went wrong. The professional comes back at no cost within the guarantee, and the Bora team follows up.',
  'Do que precisas em casa?':
      'What do you need at home?',
  'Documentos verificados':
      'Documents verified',
  'Em dinheiro só até {0}. Acima disso, só cartão ou MB Way.':
      'Cash only up to {0}. Above that, only card or MB Way.',
  'Escolhe como queres pagar.':
      'Choose how you want to pay.',
  'Escolhe como vais pagar. Os outros orçamentos ficam recusados.':
      'Choose how you will pay. The other quotes will be declined.',
  'Escolhe de 1 a 5 estrelas.':
      'Choose from 1 to 5 stars.',
  'Escolhe o trabalho. Nos de preço fixo vês já o valor; nos outros pedes orçamento grátis e escolhes o profissional.':
      'Pick the job. Fixed-price jobs show the price right away; for the others you ask for a free quote and choose the professional.',
  'Escolhe uma hora com mais antecedência.':
      'Choose a time further ahead.',
  'Escolhe uma hora com pelo menos {0} h de antecedência.':
      'Choose a time at least {0} h ahead.',
  'Escolhe uma quantidade entre {0} e {1}.':
      'Choose a quantity between {0} and {1}.',
  'Escolhe uma quantidade válida.':
      'Choose a valid quantity.',
  'Esta conta não é de profissional.':
      'This is not a professional account.',
  'Este orçamento já não é válido. Escolhe outro ou espera por novos.':
      'This quote is no longer valid. Choose another one or wait for new ones.',
  'Este pedido já recebeu todos os orçamentos.':
      'This request has already received all its quotes.',
  'Este pedido não é teu ou já não podes mexer nele.':
      'This request is not yours or you can no longer change it.',
  'Este profissional já não está livre nessa hora. Escolhe outro orçamento.':
      'This professional is no longer free at that time. Choose another quote.',
  'Este serviço ainda não está disponível para marcar. Tenta mais tarde ou pede um orçamento.':
      'This service cannot be booked yet. Try later or ask for a quote.',
  'Este serviço já não está disponível. Escolhe outro.':
      'This service is no longer available. Choose another one.',
  'Este valor passa o limite para pagar em dinheiro.':
      'This amount is over the limit for paying in cash.',
  'Ex.: o móvel está na sala, 2.º andar sem elevador, há estacionamento à porta…':
      'E.g.: the furniture is in the living room, 2nd floor with no lift, parking at the door…',
  'Extras aceites':
      'Accepted extras',
  'Falta a foto do trabalho feito.':
      'The photo of the finished work is missing.',
  'Falta a localidade.':
      'The town is missing.',
  'Falta a morada. Escreve a rua e a localidade.':
      'The address is missing. Write the street and the town.',
  'Falta a rua e o número.':
      'The street and number are missing.',
  'Falta responder: {0}':
      'Still to answer: {0}',
  'Foto enviada.':
      'Photo sent.',
  'Fotos':
      'Photos',
  'Fotos ({0} de {1})':
      'Photos ({0} of {1})',
  'Garantia até':
      'Guarantee until',
  'Inclui':
      'Includes',
  'Incluídos no preço':
      'Included in the price',
  'Incluídos: {0}':
      'Included: {0}',
  'Já avaliaste este trabalho.':
      'You have already rated this job.',
  'Já chegaste ao limite de fotos deste pedido.':
      'You have reached the photo limit for this request.',
  'Já tens {0} fotos — é o máximo.':
      'You already have {0} photos — that is the maximum.',
  'Localidade':
      'Town',
  'MB Way':
      'MB Way',
  'MB Way — brevemente':
      'MB Way — coming soon',
  'Mais':
      'More',
  'Mais alguma coisa? (opcional)':
      'Anything else? (optional)',
  'Manter o pedido':
      'Keep the request',
  'Materiais':
      'Materials',
  'Menos':
      'Less',
  'Mensagens':
      'Messages',
  'Montagem de móveis, pequenas reparações, jardim e mais — feitos por profissionais da tua zona. Estamos quase a abrir.':
      'Furniture assembly, small repairs, garden work and more — done by professionals in your area. We are almost open.',
  'Motivo (opcional)':
      'Reason (optional)',
  'Novo no Bora':
      'New on Bora',
  'Não consegui abrir as fotos. Tenta outra vez.':
      'I couldn\'t open your photos. Try again.',
  'Não consegui abrir o telefone. O número é {0}.':
      'I couldn\'t open the phone app. The number is {0}.',
  'Não consegui enviar {0} foto(s). Podes juntá-las no ecrã do pedido.':
      'I couldn\'t send {0} photo(s). You can add them on the request screen.',
  'Não consegui guardar a foto. Tenta outra vez.':
      'I couldn\'t save the photo. Try again.',
  'Não encontrámos profissional disponível para esta hora. Experimenta marcar outra hora.':
      'We couldn\'t find a professional available at this time. Try booking another time.',
  'Não foi possível carregar as mensagens. Verifica a ligação.':
      'The messages could not be loaded. Check your connection.',
  'Não incluídos':
      'Not included',
  'O pedido de orçamento é grátis e sem compromisso. Até {0} profissionais respondem com o preço, o prazo e o que inclui; tu comparas, escolhes e só aí decides como pagar.':
      'Asking for a quote is free and with no commitment. Up to {0} professionals reply with the price, the timing and what is included; you compare, choose, and only then decide how to pay.',
  'O pedido já mudou entretanto. Atualiza para veres como está agora.':
      'The request has changed in the meantime. Refresh to see how it is now.',
  'O profissional não juntou fotos.':
      'The professional did not add photos.',
  'O profissional pede mais {0}':
      'The professional is asking for {0} more',
  'O profissional só vê a rua e o número depois de aceitar o trabalho.':
      'The professional only sees the street and number after accepting the job.',
  'O que correu mal?':
      'What went wrong?',
  'O que escreveste':
      'What you wrote',
  'O teu pedido':
      'Your request',
  'O teu profissional':
      'Your professional',
  'O total passa a {0}. Motivo: {1}':
      'The total becomes {0}. Reason: {1}',
  'O trabalho':
      'The job',
  'O trabalho feito':
      'The work done',
  'Obrigado pela avaliação!':
      'Thanks for your rating!',
  'Obrigado! Trabalho confirmado.':
      'Thank you! Job confirmed.',
  'Ofício':
      'Trade',
  'Orçamento aceite. O profissional já foi avisado.':
      'Quote accepted. The professional has been notified.',
  'Orçamentos recebidos ({0})':
      'Quotes received ({0})',
  'Os meus pedidos':
      'My requests',
  'Outras':
      'Others',
  'Pedido cancelado.':
      'Request cancelled.',
  'Pedido cancelado. Taxa de cancelamento: {0}.':
      'Request cancelled. Cancellation fee: {0}.',
  'Pedido de orçamento enviado! Avisamos-te quando chegarem respostas.':
      'Quote request sent! We will let you know when replies arrive.',
  'Pedido feito! Estamos a procurar um profissional para ti.':
      'Request placed! We are looking for a professional for you.',
  'Pedido para refazer':
      'Redo requested',
  'Pedido para refazer enviado.':
      'Redo request sent.',
  'Pedir orçamento — grátis, até {0} profissionais respondem':
      'Ask for a quote — free, up to {0} professionals reply',
  'Pedir orçamentos grátis':
      'Ask for free quotes',
  'Pedir para refazer':
      'Ask for a redo',
  'Pediste para refazer. O profissional e a equipa do Bora já foram avisados.':
      'You asked for a redo. The professional and the Bora team have been notified.',
  'Podes cancelar sem pagar nada.':
      'You can cancel without paying anything.',
  'Prazo':
      'Timing',
  'Precisa da tua resposta':
      'Needs your answer',
  'Preço a confirmar':
      'Price to be confirmed',
  'Profissional a caminho':
      'Professional on the way',
  'Profissional chegou':
      'Professional has arrived',
  'Profissional confirmado':
      'Professional confirmed',
  'Quando e onde':
      'When and where',
  'Quando pedires um trabalho para casa, acompanhas tudo aqui.':
      'When you request a home job, you follow everything here.',
  'Quantas horas?':
      'How many hours?',
  'Quantidade':
      'Quantity',
  'Quantos móveis?':
      'How many pieces of furniture?',
  'Recusado':
      'Declined',
  'Retirado pelo profissional':
      'Withdrawn by the professional',
  'Sem acesso à câmara. Autoriza nas definições do telemóvel, ou escolhe da galeria.':
      'No camera access. Allow it in your phone settings, or choose from the gallery.',
  'Sem acesso às fotos. Autoriza nas definições do telemóvel.':
      'No access to photos. Allow it in your phone settings.',
  'Sem custo de cancelamento.':
      'No cancellation fee.',
  'Só é cobrado se aceitares.':
      'Only charged if you accept.',
  'Taxa de cancelamento: {0}.':
      'Cancellation fee: {0}.',
  'Tens orçamentos para ver':
      'You have quotes to see',
  'Total (indicativo)':
      'Total (estimate)',
  'Trabalho concluído':
      'Job done',
  'Trabalho em curso':
      'Work in progress',
  'Valor extra aceite.':
      'Extra amount accepted.',
  'Valor extra recusado. O profissional já foi avisado.':
      'Extra amount declined. The professional has been notified.',
  'Valor indicativo — o valor final é calculado pelo Bora quando confirmas.':
      'Estimate — the final amount is calculated by Bora when you confirm.',
  'Válido até':
      'Valid until',
  'desde {0} por hora':
      'from {0} per hour',
  'desde {0} por móvel':
      'from {0} per piece',
  '{0} de {1} · {2}':
      '{0} of {1} · {2}',
  '{0} estrelas':
      '{0} stars',
  '{0} h':
      '{0} h',
  '{0} móveis':
      '{0} pieces of furniture',
  '{0} trabalhos feitos':
      '{0} jobs done',
  '{0}/{1}/{2} às {3}:{4}':
      '{0}/{1}/{2} at {3}:{4}',
  'À espera de orçamentos':
      'Waiting for quotes',
  'À espera do pagamento':
      'Waiting for payment',
  'À parte: {0}':
      'Extra: {0}',
  'À procura de profissional':
      'Looking for a professional',
  '× {0}':
      '× {0}',
  '≈ {0} h':
      '≈ {0} h',
  '≈ {0} h {1} min':
      '≈ {0} h {1} min',
  '≈ {0} min':
      '≈ {0} min',
  '★ {0} ({1}) · {2} trabalhos':
      '★ {0} ({1}) · {2} jobs',
  'A Casa ainda não está ligada. Avisamos-te quando abrir.':
      'Home services aren\'t switched on yet. We\'ll let you know when they open.',
  'A cobrar ao cliente em dinheiro: {0}':
      'To collect from the customer in cash: {0}',
  'A comissão só conta nos trabalhos concluídos. O que recebes em dinheiro abate no acerto da semana.':
      'Commission only applies to completed jobs. Cash you receive is deducted in the weekly settlement.',
  'A câmara não respondeu. Fecha-a e tenta outra vez.':
      'The camera didn\'t respond. Close it and try again.',
  'A enviar…':
      'Sending…',
  'A equipa Bora está a rever os teus dados e cada ofício. Avisamos-te assim que estiver aprovado.':
      'The Bora team is reviewing your details and each trade. We\'ll let you know as soon as you\'re approved.',
  'A minha disponibilidade':
      'My availability',
  'A receber no acerto':
      'To receive in the settlement',
  'A receber ofertas':
      'Receiving offers',
  'A trabalhar':
      'Working',
  'A tua conta da Casa está em revisão pela equipa Bora. Contacta o suporte para saberes mais.':
      'Your Home services account is being reviewed by the Bora team. Contact support to find out more.',
  'A tua conta de profissional da Casa não está ativa.':
      'Your Home services professional account isn\'t active.',
  'A tua disponibilidade':
      'Your availability',
  'A tua sessão expirou. Volta a entrar e tenta de novo.':
      'Your session has expired. Sign in again and try once more.',
  'Aceita ou recusa.':
      'Accept or decline.',
  'Aceite pelo cliente':
      'Accepted by the customer',
  'Aceite — prepara-te':
      'Accepted — get ready',
  'Acertos semanais':
      'Weekly settlements',
  'Adiciona uma foto de perfil — os clientes escolhem pela foto.':
      'Add a profile photo — customers choose by the photo.',
  'Adicionar janela':
      'Add time slot',
  'Ainda não':
      'Not yet',
  'Ainda não enviaste nenhum documento.':
      'You haven\'t sent any documents yet.',
  'Ainda não enviaste.':
      'Not sent yet.',
  'Ainda não há acertos.':
      'No settlements yet.',
  'Ainda não há mensagens.':
      'No messages yet.',
  'Ainda não marcaste a tua disponibilidade — sem ela não recebes ofertas. Toca aqui.':
      'You haven\'t set your availability yet — without it you won\'t get offers. Tap here.',
  'Ainda não marcaste nada. Toca no + de um dia para adicionar um horário.':
      'Nothing set yet. Tap the + on a day to add a time slot.',
  'Ainda não tens ofícios.':
      'You don\'t have any trades yet.',
  'Ainda não tens trabalhos pagos.':
      'You don\'t have any paid jobs yet.',
  'Anexa a apólice do seguro de acidentes de trabalho.':
      'Attach your work accident insurance policy.',
  'Anexa a apólice. Pedimos o número e a validade para te avisar antes de caducar.':
      'Attach the policy. We ask for the number and expiry date so we can warn you before it expires.',
  'Anexa o cartão de cidadão.':
      'Attach your citizen card.',
  'Apresentação (opcional)':
      'About you (optional)',
  'Aprovado':
      'Approved',
  'Apólice do seguro *':
      'Insurance policy *',
  'Avaliar depois':
      'Rate later',
  'Avaliar o cliente':
      'Rate the customer',
  'Berbequim, chaves, nível, escada…':
      'Drill, spanners, spirit level, ladder…',
  'Cada ofício é aprovado à parte. Só recebes trabalhos dos ofícios aprovados.':
      'Each trade is approved separately. You only get jobs for approved trades.',
  'Caduca daqui a {0} dias.':
      'Expires in {0} days.',
  'Caduca hoje.':
      'Expires today.',
  'Caducado':
      'Expired',
  'Caducou. Envia o documento novo.':
      'It has expired. Send the new document.',
  'Candidatar de novo':
      'Apply again',
  'Candidatura em análise':
      'Application under review',
  'Candidatura enviada! Vamos rever os teus dados e cada ofício.':
      'Application sent! We\'ll review your details and each trade.',
  'Candidatura recusada':
      'Application declined',
  'Cartão de cidadão':
      'Citizen card',
  'Cartão de cidadão *':
      'Citizen card *',
  'Certificado DGEG (eletricidade)':
      'DGEG certificate (electrical)',
  'Certificado DGEG (gás)':
      'DGEG certificate (gas)',
  'Cheguei':
      'I\'ve arrived',
  'Comissão do Bora':
      'Bora commission',
  'Como correu com o cliente?':
      'How did it go with the customer?',
  'Comprovativo de atividade':
      'Proof of self-employment',
  'Concluir':
      'Finish',
  'Concluir o trabalho?':
      'Finish the job?',
  'Concluir trabalho':
      'Finish job',
  'Concluído e confirmado':
      'Finished and confirmed',
  'Concluído — à espera do cliente':
      'Finished — waiting for the customer',
  'Conta desativada':
      'Account deactivated',
  'Conta suspensa para revisão':
      'Account suspended for review',
  'Depois de aprovado, ligas e desligas cada ofício no teu painel.':
      'Once approved, you switch each trade on and off in your dashboard.',
  'Desistir':
      'Give up',
  'Desistir deste trabalho':
      'Give up this job',
  'Desistir deste trabalho?':
      'Give up this job?',
  'Desististe do trabalho.':
      'You gave up the job.',
  'Desligado — sem ofertas':
      'Off — no offers',
  'Disponibilidade':
      'Availability',
  'Disponibilidade guardada.':
      'Availability saved.',
  'Diz o que está incluído no preço.':
      'Say what\'s included in the price.',
  'Documento enviado. Vamos rever em breve.':
      'Document sent. We\'ll review it soon.',
  'Documentos':
      'Documents',
  'Documentos e validades':
      'Documents and expiry dates',
  'Documentos enviados':
      'Documents sent',
  'Domingo':
      'Sunday',
  'Duração estimada':
      'Estimated duration',
  'Em análise (precisa de documento DGEG/IMPIC)':
      'Under review (needs a DGEG/IMPIC document)',
  'Envia o teu preço':
      'Send your price',
  'Enviar candidatura':
      'Send application',
  'Enviar de novo':
      'Send again',
  'Enviar orçamento':
      'Send quote',
  'Enviar orçamento de {0}?':
      'Send a quote of {0}?',
  'Equipa Bora':
      'Bora team',
  'Escolhe pelo menos um ofício.':
      'Choose at least one trade.',
  'Escolhe uma sugestão para te mostrarmos trabalhos perto de ti.':
      'Pick a suggestion so we can show you jobs near you.',
  'Escolher a validade':
      'Choose the expiry date',
  'Escolher a validade *':
      'Choose the expiry date *',
  'Escreve uma mensagem':
      'Write a message',
  'Esta semana':
      'This week',
  'Esta semana ({0} a {1})':
      'This week ({0} to {1})',
  'Este trabalho já mudou de estado. Atualiza a lista.':
      'This job has already changed status. Refresh the list.',
  'Este trabalho já não está disponível.':
      'This job is no longer available.',
  'Este valor passa o limite do pagamento em dinheiro.':
      'This amount is over the cash payment limit.',
  'Estou a caminho':
      'I\'m on my way',
  'Ex.: 10 anos a montar cozinhas, tenho escada e berbequim…':
      'E.g. 10 years fitting kitchens, I have a ladder and a drill…',
  'Ex.: buchas e parafusos; o sifão novo é do cliente.':
      'E.g. wall plugs and screws; the new trap is the customer\'s.',
  'Ex.: montar o roupeiro de 3 portas e fixar à parede.':
      'E.g. assemble the 3-door wardrobe and fix it to the wall.',
  'Ex.: o sifão estava partido, tive de pôr um novo.':
      'E.g. the trap was broken, I had to fit a new one.',
  'Ex.: posso ir no dia marcado de manhã.':
      'E.g. I can come on the booked day in the morning.',
  'Falha ao enviar a foto{0}. Tenta escolher ou tirar a foto de novo.':
      'Couldn\'t send the photo{0}. Try choosing or taking the photo again.',
  'Falta a morada.':
      'The address is missing.',
  'Falta o documento de {0}.':
      'The document for {0} is missing.',
  'Falta: {0}':
      'Missing: {0}',
  'Faz pequenos trabalhos de casa perto de ti: montar móveis, pendurar e fixar, pequenas reparações, jardim e pequenas mudanças. Tu escolhes os ofícios, os dias e a zona.':
      'Do small home jobs near you: furniture assembly, hanging and mounting, small repairs, garden work and small moves. You choose the trades, the days and the area.',
  'Fim da janela':
      'End of time slot',
  'Foi recusado. Envia outra vez.':
      'It was declined. Send it again.',
  'Foi recusado: {0}':
      'It was declined: {0}',
  'Foto de perfil *':
      'Profile photo *',
  'Fotos do trabalho':
      'Job photos',
  'Ganha com trabalhos de casa':
      'Earn with home jobs',
  'Ganhas':
      'You earn',
  'Ganhas (estimado para {0})':
      'You earn (estimated for {0})',
  'Ganhas {0}':
      'You earn {0}',
  'Ganhaste':
      'You earned',
  'Ganhaste esta semana':
      'You earned this week',
  'Ganhos':
      'Earnings',
  'Guardar disponibilidade':
      'Save availability',
  'Indica o número e a validade do documento.':
      'Enter the document number and expiry date.',
  'Indica o teu nome.':
      'Enter your name.',
  'Indica o valor e o motivo.':
      'Enter the amount and the reason.',
  'Indica um preço válido (ex.: 45 ou 45,50).':
      'Enter a valid price (e.g. 45 or 45.50).',
  'Indica um telemóvel válido.':
      'Enter a valid mobile number.',
  'Iniciar trabalho':
      'Start job',
  'Início da janela':
      'Start of time slot',
  'Já caducou. Envia o novo.':
      'It has already expired. Send the new one.',
  'Já chegaste ao limite de fotos deste trabalho.':
      'You\'ve reached the photo limit for this job.',
  'Já enviaste o teu orçamento.':
      'You\'ve already sent your quote.',
  'Já enviaste o teu orçamento. Avisamos-te se o cliente o escolher.':
      'You\'ve already sent your quote. We\'ll let you know if the customer picks it.',
  'Já está tudo guardado.':
      'Everything is already saved.',
  'Já falta pouco para a hora marcada.':
      'It\'s too close to the booked time.',
  'Já preenchemos os teus dados a partir do teu outro perfil. Só falta o que é da Casa.':
      'We\'ve filled in your details from your other profile. Only the Home services part is left.',
  'Liga pelo menos um ofício para receberes ofertas.':
      'Switch on at least one trade to get offers.',
  'Marca os dias e as horas em que aceitas trabalhos. Só recebes ofertas que cabem numa janela que marcaste.':
      'Set the days and hours when you take jobs. You only get offers that fit in a slot you set.',
  'Montar móveis, pendurar e fixar, pequenas reparações, jardim e pequenas mudanças. Tu escolhes os ofícios, os dias e a zona.':
      'Furniture assembly, hanging and mounting, small repairs, garden work and small moves. You choose the trades, the days and the area.',
  'Motivo':
      'Reason',
  'Motivo: {0}':
      'Reason: {0}',
  'No local':
      'On site',
  'Nome completo *':
      'Full name *',
  'Novo trabalho de casa':
      'New home job',
  'Não conseguimos ligar ao Bora. Verifica a rede.':
      'We couldn\'t connect to Bora. Check your connection.',
  'Não foi possível abrir a câmara. Tenta outra vez.':
      'Couldn\'t open the camera. Try again.',
  'Não foi possível abrir o telefone.':
      'Couldn\'t open the phone app.',
  'Não foi possível carregar os ofícios.':
      'Couldn\'t load the trades.',
  'Não foi possível guardar.':
      'Couldn\'t save.',
  'Não foi possível ler a imagem. Tira ou escolhe a foto de novo.':
      'Couldn\'t read the image. Take or choose the photo again.',
  'Não me interessa':
      'Not interested',
  'Não tens permissão para fazer isto.':
      'You\'re not allowed to do this.',
  'Número da apólice':
      'Policy number',
  'Número do certificado':
      'Certificate number',
  'Número do documento (opcional)':
      'Document number (optional)',
  'O Bora fica com {0}% de cada trabalho concluído. O resto é teu.':
      'Bora keeps {0}% of each completed job. The rest is yours.',
  'O cliente confirma na app. O pagamento entra no acerto da semana.':
      'The customer confirms in the app. The payment goes into the weekly settlement.',
  'O cliente confirma na app. Recebe agora em dinheiro: {0}.':
      'The customer confirms in the app. Collect it now in cash: {0}.',
  'O cliente pediu para refazer':
      'The customer asked for it to be redone',
  'O cliente pediu para refazer. Combina com ele pelas mensagens o dia para voltar.':
      'The customer asked for it to be redone. Agree a day to come back through the messages.',
  'O cliente tem de aceitar na app. Só faças o trabalho extra depois de ele aceitar.':
      'The customer has to accept in the app. Only do the extra work after they accept.',
  'O contacto do cliente aparece quando o pedido estiver confirmado e pago.':
      'The customer\'s contact appears once the booking is confirmed and paid.',
  'O fim tem de ser depois do início.':
      'The end has to be after the start.',
  'O pagamento com cartão ainda não está disponível.':
      'Card payment isn\'t available yet.',
  'O pedido volta a ser oferecido a outro profissional. Desistir muitas vezes conta na tua avaliação.':
      'The booking will be offered to another professional. Giving up often counts against your rating.',
  'O que falta':
      'What\'s missing',
  'O que inclui *':
      'What\'s included *',
  'O que o cliente paga pelo trabalho todo.':
      'What the customer pays for the whole job.',
  'O que o cliente pediu':
      'What the customer asked for',
  'O telemóvel não deixou o Bora usar a câmara. Abre as Definições do telemóvel, vai a Apps, Bora, Permissões, e ativa a Câmara (e as Fotos). Depois tenta outra vez.':
      'Your phone didn\'t let Bora use the camera. Open your phone\'s Settings, go to Apps, Bora, Permissions, and turn on Camera (and Photos). Then try again.',
  'Obrigado pela avaliação.':
      'Thanks for the rating.',
  'Ofertas para ti':
      'Offers for you',
  'Orçamento':
      'Quote',
  'Orçamento enviado. Avisamos-te se o cliente aceitar.':
      'Quote sent. We\'ll let you know if the customer accepts.',
  'Orçamento retirado.':
      'Quote withdrawn.',
  'Os materiais estão incluídos no preço':
      'Materials are included in the price',
  'Os meus ofícios':
      'My trades',
  'Os meus papéis':
      'My roles',
  'Os meus trabalhos':
      'My jobs',
  'Os teus ofícios':
      'Your trades',
  'Os teus ofícios *':
      'Your trades *',
  'Os valores da Casa ainda estão a ser aprovados.':
      'Home services rates are still being approved.',
  'Os valores da Casa ainda estão a ser aprovados. Tenta mais tarde.':
      'Home services rates are still being approved. Try again later.',
  'Outro documento':
      'Other document',
  'Para concluir, tira pelo menos uma foto de como ficou (depois).':
      'To finish, take at least one photo of how it turned out (after).',
  'Para pequenas mudanças e transporte de móveis.':
      'For small moves and carrying furniture.',
  'Passa ao profissional seguinte.':
      'It goes to the next professional.',
  'Pedido de orçamento':
      'Quote request',
  'Pedido de orçamento — {0} de {1} já orçaram':
      'Quote request — {0} of {1} have already quoted',
  'Pedido de orçamento — {0} já orçaram':
      'Quote request — {0} have already quoted',
  'Pedido enviado ao cliente. Espera que ele aceite.':
      'Request sent to the customer. Wait for them to accept.',
  'Pedir ao cliente':
      'Ask the customer',
  'Pedir valor extra':
      'Ask for an extra amount',
  'Percebi':
      'Got it',
  'Precisa de documento DGEG/IMPIC.':
      'Needs a DGEG/IMPIC document.',
  'Preço fechado *':
      'Fixed price *',
  'Preço fixo':
      'Fixed price',
  'Quarta':
      'Wednesday',
  'Quero candidatar-me':
      'I want to apply',
  'Quinta':
      'Thursday',
  'Raio de serviço: {0} km':
      'Service radius: {0} km',
  'Recebido em mão':
      'Received in hand',
  'Recusado pelo cliente':
      'Declined by the customer',
  'Recusado: {0}':
      'Declined: {0}',
  'Recusar este trabalho?':
      'Decline this job?',
  'Registo IMPIC':
      'IMPIC registration',
  'Responde até {0}':
      'Reply by {0}',
  'Retirar orçamento':
      'Withdraw quote',
  'Rever':
      'Review',
  'Segunda':
      'Monday',
  'Seguro de acidentes de trabalho':
      'Work accident insurance',
  'Seguro de acidentes de trabalho *':
      'Work accident insurance *',
  'Seguro de responsabilidade civil':
      'Liability insurance',
  'Sem acesso à câmara':
      'No camera access',
  'Sem comissão até {0}. Depois, o Bora fica com {1}% de cada trabalho concluído.':
      'No commission until {0}. After that, Bora keeps {1}% of each completed job.',
  'Sem disponibilidade marcada não recebes ofertas. Podes mudar depois.':
      'Without availability set you won\'t get offers. You can change it later.',
  'Sem ofertas agora. Quando houver, tocamos e aparecem aqui.':
      'No offers right now. When there are, we\'ll ring and they\'ll show up here.',
  'Sem rede. Tenta outra vez.':
      'No connection. Try again.',
  'Sem trabalhos marcados.':
      'No jobs booked.',
  'Semana de {0} a {1}':
      'Week of {0} to {1}',
  'Ser profissional de Casa':
      'Become a Home services pro',
  'Sexta':
      'Friday',
  'Suspenso':
      'Suspended',
  'Sábado':
      'Saturday',
  'Telemóvel *':
      'Mobile *',
  'Tenho as minhas ferramentas':
      'I have my own tools',
  'Tenho carrinha':
      'I have a van',
  'Tens alterações por guardar.':
      'You have unsaved changes.',
  'Tens documentos a caducar. Toca para enviar os novos.':
      'You have documents about to expire. Tap to send the new ones.',
  'Tens documentos em falta ou recusados. Toca para enviar.':
      'You have missing or declined documents. Tap to send them.',
  'Terça':
      'Tuesday',
  'Tira pelo menos uma foto de como ficou antes de concluir.':
      'Take at least one photo of how it turned out before finishing.',
  'Trabalho aceite — está nos teus trabalhos.':
      'Job accepted — it\'s in your jobs.',
  'Trabalhos':
      'Jobs',
  'Valor':
      'Amount',
  'Valor extra':
      'Extra amount',
  'Ver e orçar':
      'View and quote',
  'Válido até {0}':
      'Valid until {0}',
  'Vê as fotos e orça.':
      'See the photos and quote.',
  'Zona base (morada ou localidade)':
      'Base area (address or town)',
  'a {0} km':
      '{0} km away',
  'comissão {0}':
      'commission {0}',
  'em dinheiro':
      'in cash',
  'o Bora paga-te':
      'Bora pays you',
  'pago em {0}':
      'paid on {0}',
  'por pagar':
      'unpaid',
  'tu pagas ao Bora':
      'you pay Bora',
  '{0} A candidatura já ficou registada — toca em "Enviar candidatura" para enviar os documentos que faltam.':
      '{0} Your application is already registered — tap "Send application" to send the missing documents.',
  '{0} A candidatura já ficou registada — toca em "Enviar candidatura" para gravar os dados fiscais.':
      '{0} Your application is already registered — tap "Send application" to save your tax details.',
  '{0} de {1} orçamentos recebidos':
      '{0} of {1} quotes received',
  '{0} fotos':
      '{0} photos',
  '{0} orçamentos recebidos':
      '{0} quotes received',
  '{0} trabalhos':
      '{0} jobs',
  '{0} — anexado':
      '{0} — attached',
  'À espera do cliente':
      'Waiting for the customer',
  'À hora':
      'Hourly',
  'É um preço fechado: se o cliente aceitar, o trabalho é teu por este valor.':
      'It\'s a fixed price: if the customer accepts, the job is yours at this amount.',
  '🔧 Novo trabalho de casa!':
      '🔧 New home job!',
  '🔧 Pedido de orçamento!':
      '🔧 Quote request!',
  'Casa e manutenção':
      'Home & maintenance',
  'Casa e Manutenção':
      'Home & Maintenance',
  'Casa e\nManutenção':
      'Home &\nMaintenance',
  'A minha Casa':
      'My Home jobs',
  'Vê e aceita trabalhos perto de ti':
      'See and accept jobs near you',
  // M10 b2-textos (09/11/2026): badge de cobrança do estafeta no formato de
  // Portugal ("7,50 €" — o símbolo vem no valor). Acrescentado a mao.
  'COBRAR EM DINHEIRO: {0}{1}':
      'CHARGE IN CASH: {0}{1}',
  // 30/10/2026 (gorjetas-taxa): gorjeta do carrinho junto da compra e o que o
  // estafeta recebe (tool/l10n/traducoes/pt-en-30-gorjetas-taxa.json).
  'A gorjeta vai toda para o estafeta.':
      'The whole tip goes to the courier.',
  'Gorjeta {0} · taxa do pagamento −{1} · recebes {2}':
      'Tip {0} · payment fee −{1} · you get {2}',
  'As de cartão e MB WAY entram no acerto da semana. Nas dadas depois, sai a taxa do pagamento.':
      'Card and MB WAY tips go into your weekly settlement. Tips given afterwards have the payment fee taken off.',
  // 29/10/2026 (missao-geral): escada de premios do check-in — levantar agora
  // ou continuar (tool/l10n/traducoes/pt-en-28-checkin-escada.json).
  'Entra na tua conta para escolher o prémio.':
      'Sign in to choose your prize.',
  'Já não tens nenhum prémio guardado.':
      'You no longer have a saved prize.',
  'Este prémio já foi levantado.':
      'This prize has already been claimed.',
  'Este já é o prémio maior: só dá para levantar.':
      'This is already the biggest prize: you can only claim it.',
  'Não foi possível. Tenta de novo.':
      'That didn\'t work. Try again.',
  'Fechar o mês':
      'Close the month',
  'Amanhã começa a tua sequência no Dia 1.':
      'Tomorrow your streak starts on Day 1.',
  'Dia {0}: {1}':
      'Day {0}: {1}',
  'Chegaste ao dia {0}: ganhaste {1}!':
      'You reached day {0}: you won {1}!',
  'Levantar agora: {0} (a tua sequência volta ao dia 1)':
      'Claim now: {0} (your streak goes back to day 1)',
  'Continuar: no dia {0} trocas por {1}':
      'Continue: on day {0} you swap it for {1}',
  'Tens guardado: {0}':
      'Saved for you: {0}',
  'Tens guardado: {0} até {1}':
      'Saved for you: {0} until {1}',
  'Levantar':
      'Claim',
  'Prémio levantado! Já está em "Por usar".':
      'Prize claimed! It\'s now under "Ready to use".',
  'Próximo · falta 1 dia':
      'Next · 1 day to go',
  'Próximo · faltam {0} dias':
      'Next · {0} days to go',
  // 28/10/2026 (missao-geral, final-app 1.b): fatura com NIF e entrega gratis
  // tambem nas lojas parceiras (tool/l10n/traducoes/pt-en-26-fatura-nif.json).
  'A Bora fatura em seu nome; os produtos vão com o talão da loja.':
      'Bora invoices in your name; the products come with the store\'s receipt.',
  'A Bora fatura o serviço em seu nome.':
      'Bora invoices the service in your name.',
  'A loja fatura os produtos e a Bora o resto, as duas com o seu NIF.':
      'The store invoices the products and Bora the rest, both with your tax number.',
  'Ainda não deu. Tenta de novo daqui a pouco.':
      'Not yet. Try again in a moment.',
  'Ainda não tens NIF guardado.':
      'You don\'t have a tax number saved yet.',
  'Apagar os dados de faturação?':
      'Delete your billing details?',
  'Dados de faturação':
      'Billing details',
  'Dados de faturação apagados.':
      'Billing details deleted.',
  'Dados de faturação guardados.':
      'Billing details saved.',
  'Entrega grátis a partir de {0}':
      'Free delivery from {0}',
  'Fatura com NIF {0}':
      'Invoice with tax number {0}',
  'Fatura com NIF {0} · {1}':
      'Invoice with tax number {0} · {1}',
  'NIF':
      'Tax number (NIF)',
  'NIF e nome para as tuas faturas':
      'Tax number and name for your invoices',
  'NIF guardado: {0}':
      'Saved tax number: {0}',
  'NIF inválido. Confere os 9 dígitos.':
      'Invalid tax number. Check the 9 digits.',
  'NIF registado na fatura.':
      'Tax number added to the invoice.',
  'Nome na fatura (opcional)':
      'Name on the invoice (optional)',
  'Não foi possível apagar. Tenta de novo.':
      'Couldn\'t delete. Try again.',
  'Não foi possível guardar. Tenta de novo.':
      'Couldn\'t save. Try again.',
  'Não foi possível ler os teus dados. Tenta de novo.':
      'Couldn\'t read your details. Try again.',
  'O NIF ainda não ficou na fatura deste pedido.':
      'Your tax number isn\'t on this order\'s invoice yet.',
  'O NIF e o nome deixam de estar guardados. Os pedidos já feitos não mudam.':
      'Your tax number and name will no longer be saved. Orders already placed do not change.',
  'O NIF não é válido. Confere os 9 dígitos ou desliga a fatura com NIF.':
      'The tax number is not valid. Check the 9 digits or turn off the invoice with tax number.',
  'O NIF é opcional. Guardado aqui, vem já preenchido quando pedires fatura com NIF.':
      'The tax number is optional. Saved here, it comes pre-filled when you ask for an invoice with a tax number.',
  'Quero fatura com NIF':
      'I want an invoice with my tax number',
  'Taxa base grátis; pagas só os km a mais':
      'Base fee is free; you only pay the extra km',
  // 28/10/2026 (missao-geral, C3): pedido a dinheiro com saldo/tokens — o
  // cliente vê o total e, à parte, quanto paga em dinheiro (à mão).
  'Paga em dinheiro':
      'To pay in cash',
  'Já pago com saldo/tokens':
      'Already paid with balance/tokens',
  // 21/10/2026: encomendas no motor do Bora Motorista (etiqueta nas reservas)
  // (tool/l10n/traducoes/pt-en-25-encomendas.json). O resto das palavras de
  // encomenda vive em lib/models/ride_kind_textos.dart (PT e EN juntos).
  '📦 Encomenda':
      '📦 Parcel',
  // 21/10/2026 (N2): título do histórico quando há encomendas na lista.
  'As minhas corridas e encomendas':
      'My rides and parcels',
  // 21/10/2026: prémios dos marcos do check-in (10, 15 e 30 dias seguidos)
  // (tool/l10n/traducoes/pt-en-24-checkin-marcos.json).
  'Por usar':
      'Ready to use',
  'Guardado':
      'Saved',
  'Falta 1 pedido para desbloquear o prémio':
      '1 order left to unlock the prize',
  'Usado':
      'Used',
  'Anulado':
      'Cancelled',
  'A limpeza marca-se com pelo menos 12 horas de antecedência.':
      'Cleaning must be booked at least 12 hours in advance.',
  'Essa morada fica fora da zona da lavagem.':
      'That address is outside the car wash area.',
  'Escreve a matrícula do carro.':
      'Enter the car\'s licence plate.',
  'Escreve o teu telemóvel.':
      'Enter your mobile number.',
  'Este prémio já expirou.':
      'This prize has expired.',
  'Este prémio já não está disponível.':
      'This prize is no longer available.',
  'Este serviço está em pausa de momento.':
      'This service is paused right now.',
  'Não foi possível usar o prémio. Tenta de novo.':
      'Couldn\'t use the prize. Try again.',
  'Os prémios do mês':
      'This month\'s prizes',
  'Faz o check-in todos os dias. Aos 10 dias seguidos ganhas 2 salgados da Keli (pagas só a entrega e as taxas). Aos 15, um açaí do Goola. Aos 30, escolhes 2 horas de limpeza ou uma lavagem exterior do carro.':
      'Check in every day. After 10 days in a row you get 2 savoury snacks from Keli (you only pay delivery and fees). After 15, an açaí from Goola. After 30, you choose 2 hours of cleaning or an exterior car wash.',
  'Se falhares um dia, a sequência volta ao dia 1. Depois do dia {0} recomeça no dia 1.':
      'If you miss a day, your streak goes back to day 1. After day {0} it starts again at day 1.',
  'Os meus prémios ({0})':
      'My prizes ({0})',
  'Os meus prémios':
      'My prizes',
  'Começa hoje a tua sequência.':
      'Start your streak today.',
  'Estás no dia {0} de {1}.':
      'You\'re on day {0} of {1}.',
  'Falta 1 dia para ganhares {0}.':
      '1 day left to win {0}.',
  'Faltam {0} dias para ganhares {1}.':
      '{0} days left to win {1}.',
  'dias':
      'days',
  'Ganho':
      'Won',
  'Falta 1 dia':
      '1 day left',
  'Faltam {0} dias':
      '{0} days left',
  'O teu prémio do check-in':
      'Your check-in prize',
  'Grátis: só pagas a entrega e as taxas.':
      'Free: you only pay delivery and fees.',
  'Não foi possível carregar as opções. Tenta de novo.':
      'Couldn\'t load the options. Try again.',
  'Pôr no carrinho · €{0}':
      'Add to cart · €{0}',
  'Completa as escolhas obrigatórias':
      'Complete the required choices',
  'Prémio do check-in no carrinho: pagas só a entrega e as taxas.':
      'Check-in prize in your cart: you only pay delivery and fees.',
  'Tens um prémio para esta loja: {0}.':
      'You have a prize for this store: {0}.',
  'A aplicar…':
      'Applying…',
  'Aplicar':
      'Apply',
  'Prémio no carrinho. Pagas só a entrega e as taxas.':
      'Prize in your cart. You only pay delivery and fees.',
  'Não foi possível ver os teus prémios. Puxa para tentar de novo.':
      'Couldn\'t load your prizes. Pull to try again.',
  'Os marcos do check-in · dia {0}':
      'Check-in milestones · day {0}',
  'Os marcos do check-in':
      'Check-in milestones',
  'Ainda não tens prémios. Faz o check-in todos os dias: aos 10 dias seguidos ganhas o primeiro.':
      'No prizes yet. Check in every day: after 10 days in a row you win the first one.',
  'Usados e expirados':
      'Used and expired',
  'Vale até {0}':
      'Valid until {0}',
  'Este mês já não há mais prémios de {0} dias. Fica disponível a {1}.':
      'There are no more {0}-day prizes this month. It becomes available on {1}.',
  'Falta 1 pedido para desbloquear o prémio. Tens até {0}.':
      '1 order left to unlock the prize. You have until {0}.',
  'Usado a {0}':
      'Used on {0}',
  'Expirou a {0}':
      'Expired on {0}',
  'Usar':
      'Use',
  'Escolher':
      'Choose',
  'Escreve a morada.':
      'Enter the address.',
  'Escolhe o dia e a hora.':
      'Choose the day and time.',
  'Limpeza marcada. Vês o estado em Reservas.':
      'Cleaning booked. See its status in Bookings.',
  'Lavagem pedida. Vês o estado em Reservas.':
      'Car wash requested. See its status in Bookings.',
  'O teu prémio dos {0} dias':
      'Your {0}-day prize',
  'Escolhe o teu prémio':
      'Choose your prize',
  'Não pagas nada por este serviço.':
      'You don\'t pay anything for this service.',
  '2 horas de limpeza em casa':
      '2 hours of cleaning at home',
  'Marca-se com pelo menos 12 horas de antecedência.':
      'Book at least 12 hours in advance.',
  'Marca-se com pelo menos {0} horas de antecedência.':
      'Book at least {0} hours in advance.',
  'Podes marcar para hoje.':
      'You can book for today.',
  'Escolhe uma hora que ainda não passou.':
      'Choose a time that has not passed yet.',
  'O desconto de {0} € entra sozinho no carrinho quando os produtos chegarem a {1} €. Entrega e taxas pagam-se à parte.':
      'The €{0} discount is applied automatically in the cart once your products reach €{1}. Delivery and fees are paid separately.',
  'O desconto de {0} € entra sozinho no carrinho desta loja. Entrega e taxas pagam-se à parte.':
      'The €{0} discount is applied automatically in this store\'s cart. Delivery and fees are paid separately.',
  'Lavagem exterior do carro':
      'Exterior car wash',
  'Só por fora (ducha exterior).':
      'Outside only (exterior rinse).',
  'Para agora':
      'Right now',
  'A marcar…':
      'Booking…',
  'Marcar o meu prémio':
      'Book my prize',
  'Ver os prémios do mês':
      'See this month\'s prizes',
  'Ganhaste {0}!':
      'You won {0}!',
  'Ver':
      'View',
  'Prémios do check-in diário':
      'Daily check-in prizes',
  'Prémio do check-in (pago pela Bora)':
      'Check-in prize (paid by Bora)',
  'os tokens do Dia 7':
      'the Day 7 tokens',
  '2 salgados da Keli':
      '2 savoury snacks from Keli',
  'um açaí do Goola':
      'an açaí from Goola',
  '2 horas de limpeza ou uma lavagem exterior do carro':
      '2 hours of cleaning or an exterior car wash',
  'Ao 7.º dia seguido ganhas os tokens do Dia 7.':
      'On the 7th day in a row you get the Day 7 tokens.',
  'Na Sabores do Brasil: 2 salgados grandes, coxinha ou esfirra à escolha. Pagas só a entrega e as taxas.':
      'At Sabores do Brasil: 2 large savoury snacks, coxinha or esfirra, your choice. You only pay delivery and fees.',
  'No Goola Açaí: um Goola Bowl com 3 acompanhamentos à escolha. Pagas só a entrega e as taxas.':
      'At Goola Açaí: a Goola Bowl with 3 toppings of your choice. You only pay delivery and fees.',
  'Escolhes: 2 horas de limpeza em casa ou uma lavagem do carro só por fora.':
      'You choose: 2 hours of cleaning at home or an outside-only car wash.',
  // 20/10/2026: Favor — máximo de sacos de pellets por Favor (o número vem do
  // painel, platform_settings.favor_pellets_max_sacos)
  // (tool/l10n/traducoes/pt-en-23-favor-pellets.json).
  'Pellets: máximo {0} sacos por Favor.':
      'Pellets: at most {0} bags per Favor.',
  'Pellets: máximo {0} sacos por Favor. Pede o resto noutro Favor.':
      'Pellets: at most {0} bags per Favor. Order the rest in another Favor.',
  'Pediste {0} sacos.':
      'You asked for {0} bags.',
  // 19/10/2026: limpeza por pagar em MB Way — o botão diz o que faz
  // (tool/l10n/traducoes/pt-en-22-limpeza-mbway.json).
  'Pagar com MB Way':
      'Pay with MB Way',
  // 17/10/2026: cancelamento tardio TVDE — o diálogo mostra o valor do
  // servidor e o que foi cobrado (tool/l10n/traducoes/pt-en-21-cancelamento-tardio.json).
  'Não foi possível confirmar agora o custo do cancelamento. Se o motorista já aceitou há mais de {0} min, cancelar custa o valor da corrida. Queres cancelar na mesma?':
      "We couldn't confirm the cancellation cost right now. If the driver accepted more than {0} min ago, cancelling costs the ride fare. Cancel anyway?",
  'Cancelar na mesma':
      'Cancel anyway',
  'Sim, cancelar':
      'Yes, cancel',
  'Cancelar e pagar {0} €':
      'Cancel and pay {0} €',
  'Ainda nenhum motorista aceitou. Cancelas sem custo.':
      'No driver has accepted yet. You can cancel free of charge.',
  'Cancelamento grátis durante mais {0} (conta desde que o motorista aceitou).':
      'Free cancellation for {0} more (counted from when the driver accepted).',
  'Passado esse tempo, cancelar passa a ter custo (até {0} €, o valor da corrida).':
      'After that, cancelling has a cost (up to {0} €, the ride fare).',
  'Custo de cancelamento: {0} €':
      'Cancellation cost: {0} €',
  'O motorista já aceitou há mais de {0} min. Cancelar agora custa o valor total da corrida.':
      'The driver accepted more than {0} min ago. Cancelling now costs the full ride fare.',
  'Esta corrida já está paga: o valor pago fica retido.':
      'This ride is already paid: the amount paid is kept.',
  'O valor é debitado da tua carteira Bora (se não tiveres saldo, fica como dívida).':
      "The amount is debited from your Bora wallet (if you don't have enough balance, it stays as a debt).",
  'Cancelar agora tem uma taxa de {0} €.':
      'Cancelling now has a fee of {0} €.',
  'Cancelamento sem custo.':
      'Free cancellation.',
  'Corrida cancelada. Foram cobrados {0} €.':
      'Ride cancelled. You were charged {0} €.',
  'Corrida cancelada. Sem custo.':
      'Ride cancelled. No charge.',
  'A corrida já estava cancelada.':
      'The ride was already cancelled.',
  'Sem custo':
      'No charge',
  // 15/10/2026: sessão caída volta à entrada
  // (tool/l10n/traducoes/pt-en-20-sessao-terminou.json).
  'A tua sessão terminou. Entra outra vez.':
      'Your session has ended. Please sign in again.',
  // 15/10/2026: Receita do Dia (Bora Todo Dia) — cartão da home e ecrã da
  // receita (tool/l10n/traducoes/pt-en-19-receita-do-dia.json).
  'Receita do dia': 'Recipe of the day',
  '{0} ingredientes': '{0} ingredients',
  'Ingredientes': 'Ingredients',
  'Como fazer': 'How to make it',
  'Avisar-me todos os dias às {0}h': 'Remind me every day at {0}:00',
  'Uma notificação com a receita do dia. Desligas quando quiseres.':
      'One notification with the recipe of the day. Turn it off whenever you like.',
  'A procurar o mais barato…': 'Finding the cheapest…',
  'Pôr no carrinho': 'Add to cart',
  'Não foi possível gravar agora. Tenta outra vez.':
      'Could not save right now. Please try again.',
  'Escolhe primeiro a tua morada de entrega na página inicial.':
      'First choose your delivery address on the home screen.',
  'Não encontrámos estes ingredientes nos supermercados agora. Tenta mais tarde.':
      'We could not find these ingredients in the supermarkets right now. Try again later.',
  'No carrinho do {0}': 'In your {0} cart',
  'Não há: {0}.': 'Not available: {0}.',
  'Não foi possível montar o carrinho agora. Tenta outra vez.':
      'Could not build the cart right now. Please try again.',
  // 15/10/2026: pesquisa única — a lupa leva também ao motorista, à limpeza e
  // aos serviços (tool/l10n/traducoes/pt-en-18-pesquisa-unica.json).
  'Lojas, produtos, serviços, motorista…': 'Shops, products, services, driver…',
  'Lojas, produtos e serviços…': 'Shops, products and services…',
  'Ir para': 'Go to',
  // 14/10/2026: pedir corrida nunca trava — morada escrita, botão que diz o
  // que falta (tool/l10n/traducoes/pt-en-17-pedir-nunca-trava.json).
  'Não encontrei esta morada no mapa. Escolhe uma sugestão ou acrescenta a cidade (ex.: Guarda).':
      "I couldn't find this address on the map. Pick a suggestion or add the town (e.g. Guarda).",
  'Morada encontrada no mapa.': 'Address found on the map.',
  'No mapa: {0}': 'On the map: {0}',
  'Liga a localização ou escreve a morada': 'Turn on location or type the address',
  'A procurar a tua localização…': 'Finding your location…',
  'Escolhe o ponto de recolha': 'Choose the pick-up point',
  'A calcular o preço…': 'Calculating the price…',
  'Falta o ponto de recolha: escreve a morada ou escolhe uma das tuas.':
      'The pick-up point is missing: type the address or choose one of yours.',
  'Falta o destino: escreve para onde vais ou escolhe uma das tuas moradas.':
      "The destination is missing: type where you're going or choose one of your addresses.",
  'Escolhe o destino novo': 'Choose the new destination',
  // 13/10/2026: dívida anterior no cartão do pedido (Os meus pedidos)
  // (tool/l10n/traducoes/pt-en-16-divida-anterior.json).
  'Inclui {0} € de dívida anterior': 'Includes €{0} of previous debt',
  // 13/10/2026: cartão "Check-in diário" da home (Bora Todo Dia)
  // (tool/l10n/traducoes/pt-en-15-checkin-diario.json).
  'Check-in diário': 'Daily check-in',
  'Entra todos os dias e ganha mais tokens. Se falhares um dia, voltas ao Dia 1.':
      'Come back every day and earn more tokens. Miss a day and you go back to Day 1.',
  'Confirma o teu telemóvel para ganhar tokens': 'Confirm your mobile number to earn tokens',
  'Confirmar telemóvel': 'Confirm mobile number',
  'Fazer check-in': 'Check in',
  'A fazer check-in…': 'Checking in…',
  'Ganhaste {0} tokens!': 'You earned {0} tokens!',
  'Volta amanhã para ganhar {0} tokens.': 'Come back tomorrow to earn {0} tokens.',
  'Dia {0}': 'Day {0}',
  'Saldo: {0} tokens': 'Balance: {0} tokens',
  '+{0} tokens': '+{0} tokens',
  'Não foi possível fazer o check-in. Tenta de novo.': 'Could not check in. Please try again.',
  // 12/10/2026: mudar hora / destino de uma reserva de corrida (As minhas reservas)
  // (tool/l10n/traducoes/pt-en-14-reserva-mudar-hora-destino.json).
  'Mudar hora': 'Change time',
  'Dia da viagem': 'Trip day',
  'Hora da viagem': 'Trip time',
  'Passar a reserva para {0}?': 'Move the booking to {0}?',
  'O motorista é avisado. Se já tiver outra reserva perto dessa hora, procuramos outro motorista.':
      'The driver is notified. If they already have another booking close to that time, we look for another driver.',
  'Manter como está': 'Keep as is',
  'Mudar': 'Change',
  'A reserva já estava nessa hora.': 'The booking was already at that time.',
  'Hora alterada. O teu motorista mantém-se.': 'Time changed. Your driver stays the same.',
  'Hora alterada. Vamos procurar motorista para a hora nova.':
      'Time changed. We will look for a driver for the new time.',
  'Escreve a morada nova e escolhe-a na lista.': 'Type the new address and pick it from the list.',
  'A viagem fica com {0} km.': 'The trip will be {0} km.',
  'Devolvemos {0}': 'We refund {0}',
  'Pagas {0} a menos ao motorista, em dinheiro.': 'You pay {0} less to the driver, in cash.',
  'Devolvemos {0} para o cartão ou MB Way.': 'We refund {0} to your card or MB Way.',
  'Destino mudado. Devolvemos {0}.': 'Destination changed. We refund {0}.',
  // 10/10/2026: separador Reservas com tudo o que o cliente marcou
  // (tool/l10n/traducoes/pt-en-13-reservas-num-so-sitio.json).
  '1 pessoa': '1 person',
  '{0} pessoas': '{0} people',
  'A aguardar confirmação': 'Awaiting confirmation',
  'A aguardar pagamento': 'Awaiting payment',
  'A caminho': 'On the way',
  'Agendada': 'Scheduled',
  'Ainda não tens nada marcado': 'You have nothing booked yet',
  'Ainda não tens nada no histórico': 'Nothing in your history yet',
  'Hoje às {0}': 'Today at {0}',
  'Amanhã às {0}': 'Tomorrow at {0}',
  'Ontem às {0}': 'Yesterday at {0}',
  '{0} às {1}': '{0} at {1}',
  'Concluída — confirma': 'Done — please confirm',
  'Corrida marcada': 'Scheduled ride',
  'Corrida marcada!': 'Ride booked!',
  'De {0}': 'From {0}',
  'Para {0}': 'To {0}',
  'Em curso': 'In progress',
  'Fica guardada no separador Reservas, em baixo.':
      'It is kept in the Reservas tab, at the bottom.',
  'Incluída no pacote ida e volta': 'Included in the round-trip package',
  'Limpeza': 'Cleaning',
  'Limpeza marcada!': 'Cleaning booked!',
  'Marcação': 'Appointment',
  'Mesa': 'Table',
  'Mesas, corridas para mais tarde, limpezas e marcações aparecem todas aqui.':
      'Tables, rides for later, cleanings and appointments all show up here.',
  'Mesas, limpezas e marcações aparecem todas aqui.':
      'Tables, cleanings and appointments all show up here.',
  'Motorista confirmado': 'Driver confirmed',
  'Nada cancelado': 'Nothing cancelled',
  'Não conseguimos carregar: {0}. Puxa para baixo para tentar de novo.':
      "We couldn't load: {0}. Pull down to try again.",
  'Pagas em dinheiro': 'You pay in cash',
  'Pagas em dinheiro ao motorista': 'You pay the driver in cash',
  'Por pagar': 'Not paid yet',
  'Sem motoristas disponíveis': 'No drivers available',
  'Sem pagamento antecipado': 'No prepayment',
  'Sem profissional disponível': 'No professional available',
  'Ver nas minhas reservas': 'See in my bookings',
  'À procura de motorista': 'Looking for a driver',
  'mesas': 'tables',
  'corridas': 'rides',
  'limpezas': 'cleanings',
  'marcações': 'appointments',
  // 08/10/2026: Favor de farmácia (receita por foto) e paragem em casa.
  'Não é permitido pedir itens ilegais ou armas.\nMedicamento com receita? Junta uma foto da receita — não é preciso o estafeta passar em tua casa.':
      'Ordering illegal items or weapons is not allowed.\nPrescription medicine? Attach a photo of the prescription — the courier doesn\'t need to stop at your place.',
  'Medicamento com receita? Tira uma foto ao SMS ou ao guia da receita e junta-a aqui. A farmácia só precisa do Número da receita e do Código de acesso e dispensa (e do Código de direito de opção, se quiseres uma marca mais cara). Não é preciso o estafeta passar em tua casa: ele paga na farmácia e tu pagas-lhe na entrega (até {0}).':
      'Prescription medicine? Take a photo of the SMS or the prescription guide and attach it here. The pharmacy only needs the Prescription number and the Access and dispensing code (and the Right-of-option code, if you want a more expensive brand). The courier doesn\'t need to stop at your place: they pay at the pharmacy and you pay them on delivery (up to {0}).',
  'Só é preciso se o estafeta tiver de ir buscar alguma coisa a tua casa (objeto, papel, dinheiro acima de {0}). Custa mais {1}.':
      'Only needed if the courier has to pick something up at your place (an object, a document, cash above {0}). It costs {1} more.',
  'Sem foto da receita':
      'No prescription photo',
  'Sem a foto da receita a farmácia pode não vender o medicamento.':
      'Without the prescription photo the pharmacy may not sell the medicine.',
  'Juntar foto':
      'Add photo',
  'Continuar sem foto':
      'Continue without photo',
  // M10 b2-nif (09/11/2026): Favor de farmácia exige a foto da receita.
  'Falta a foto da receita':
      'Prescription photo missing',
  'Na farmácia o estafeta só consegue comprar o medicamento com a receita. Tira uma foto ao SMS ou ao guia da receita (com o Número da receita e o Código de acesso e dispensa) e junta-a ao pedido. Se o estafeta vai buscar a receita em papel a tua casa, liga a paragem em tua casa e escolhe "Receita médica".':
      'At the pharmacy the courier can only buy the medicine with the prescription. Take a photo of the SMS or the prescription guide (with the Prescription number and the Access and dispensing code) and attach it to the order. If the courier is picking up a paper prescription at your place, turn on the stop at your place and choose "Prescription".',
  'Juntar foto da receita':
      'Add prescription photo',
  'A foto que enviaste':
      'The photo you sent',
  'Dois toques para voltar ao tamanho normal':
      'Double-tap to go back to normal size',
  'Dois dedos ou dois toques para ampliar':
      'Pinch or double-tap to zoom',
  'Não foi possível abrir a foto. Verifica a ligação e tenta de novo.':
      'Couldn\'t open the photo. Check your connection and try again.',
  // 05/10/2026: home com faixas e secções + pesquisa global (a lupa).
  '1 pedido este mês': '1 order this month',
  '{0} pedidos este mês': '{0} orders this month',
  'Os mais pedidos da Guarda': 'Most ordered in Guarda',
  'Populares na Guarda': 'Popular in Guarda',
  'Pede outra vez': 'Order again',
  'Novidades': 'New on Bora',
  'Todas as lojas': 'All stores',
  'Ver mais lojas': 'See more stores',
  'Ver tudo': 'See all',
  'Pesquisar': 'Search',
  'Pesquisas recentes': 'Recent searches',
  'Limpar': 'Clear',
  'Cozinhas populares': 'Popular cuisines',
  'Lojas, pratos, produtos…': 'Stores, dishes, products…',
  'Não encontrámos "{0}" — tenta pizza, sushi, açaí…':
      'We could not find "{0}" — try pizza, sushi, açaí…',
  'Não foi possível pesquisar agora. Verifica a ligação.':
      'Search is not available right now. Check your connection.',
  'Esta loja não está disponível de momento.':
      'This store is not available at the moment.',
  'Esta secção não está disponível de momento.':
      'This section is not available at the moment.',
  'Este produto já não está disponível.':
      'This product is no longer available.',
  // 04/10/2026 (agente tvde): TVDE em PT-PT (paragem) + partilhar viagem.
  'Como pagaste na app, o valor é devolvido automaticamente.':
      'As you paid in the app, the amount is refunded automatically.',
  'Boa viagem! O preço é o que viste ao pedir.':
      'Have a good trip! The price is the one you saw when you requested.',
  'A corrida já não permite adicionar paragens.':
      'The ride no longer allows adding stops.',
  'Abre o MBWay e confirma para adicionar a paragem.':
      'Open MBWay and confirm to add the stop.',
  'Adicionar paragem':
      'Add stop',
  'Esta corrida foi paga no cartão. A paragem é cobrada agora — só é adicionada depois de o pagamento passar.':
      'This ride was paid by card. The stop is charged now — it is only added after the payment goes through.',
  'Esta corrida foi paga por MB Way. A paragem é cobrada agora — só é adicionada depois de confirmares no MB Way.':
      'This ride was paid with MB Way. The stop is charged now — it is only added after you confirm in MB Way.',
  'Já atingiste o máximo de {0} paragens.':
      'You have reached the maximum of {0} stops.',
  'Morada da paragem':
      'Stop address',
  'Máximo de {0} paragens atingido.':
      'Maximum of {0} stops reached.',
  'Não foi possível adicionar a paragem.':
      'Could not add the stop.',
  'Não foi possível carregar as tuas corridas.':
      'Could not load your rides.',
  'Não foi possível criar o link da viagem. Tenta de novo.':
      'Could not create the trip link. Try again.',
  'Não foi possível remover a paragem.':
      'Could not remove the stop.',
  'Não recebemos a confirmação do pagamento. A paragem não foi adicionada.':
      'We did not receive the payment confirmation. The stop was not added.',
  'Pagamento devolvido — não foi possível adicionar a paragem. {0}':
      'Payment refunded — could not add the stop. {0}',
  'Paragem adicionada.':
      'Stop added.',
  'Paragem extra — {0}':
      'Extra stop — {0}',
  'Paragem {0}':
      'Stop {0}',
  'Paragens':
      'Stops',
  'Paragens ({0} × €{1})':
      'Stops ({0} × €{1})',
  'Partilhar viagem':
      'Share trip',
  'Passa por outro sítio a caminho — €{0} por paragem. A paragem não está incluída no plano.{1}':
      'Stop somewhere else on the way — €{0} per stop. The stop is not included in the plan.{1}',
  'Remover paragem':
      'Remove stop',
  'Segue a minha viagem Bora em tempo real: {0}':
      'Follow my Bora trip in real time: {0}',
  // ── cliente-app (04/10/2026) ──
  'Não foi possível abrir o calendário.':
      'Could not open the calendar.',
  'No ecrã inicial, escolhe a categoria (Restaurantes, Supermercados, etc.), seleciona a loja, adiciona produtos ao carrinho e carrega em "Finalizar Pedido". Escolhe o método de pagamento e confirma.':
      'On the home screen, choose a category (Restaurants, Supermarkets, etc.), pick the store, add products to the cart and tap "Finalizar Pedido". Choose the payment method and confirm.',
  'Quando um estafeta aceitar o teu pedido, no ecrã de acompanhamento aparece o botão de conversa para escreveres diretamente ao estafeta. Nos restaurantes parceiros também podes falar com a loja.':
      'Once a courier accepts your order, a chat button appears on the tracking screen so you can write directly to the courier. With partner restaurants you can also talk to the store.',
  'Podes cancelar o pedido no ecrã do pedido. Enquanto não houver estafeta atribuído, o cancelamento não tem custo. Se já houver um estafeta atribuído, continua a ser possível cancelar, mas é cobrada uma taxa de cancelamento (o valor aparece antes de confirmares). Depois de o estafeta recolher o pedido, já não é possível cancelar pela app — fala com o suporte.':
      'You can cancel from the order screen. While no courier is assigned, cancelling is free. If a courier is already assigned you can still cancel, but a cancellation fee applies (the amount is shown before you confirm). Once the courier has picked up the order it can no longer be cancelled in the app — contact support.',
  'Favoritos':
      'Favourites',
  'Não foi possível carregar os teus favoritos.':
      'We could not load your favourites.',
  'Ainda não tens lojas favoritas.\nToca no ♥ de uma loja para a guardar aqui.':
      'You have no favourite stores yet.\nTap the ♥ on a store to save it here.',
  'Tirar dos favoritos':
      'Remove from favourites',
  'Lojas favoritas':
      'Favourite stores',
  'As lojas que guardaste com ♥':
      'The stores you saved with ♥',
  'Não foi possível carregar. Verifica a ligação.':
      'Could not load. Check your connection.',
  'Reservar Mesa':
      'Book a Table',
  'Restaurantes':
      'Restaurants',
  'Preenche as moradas da loja e de entrega.':
      'Fill in the store and delivery addresses.',
  'Morada de entrega':
      'Delivery address',
  'Pesquisar morada de entrega':
      'Search delivery address',
  'Eliminar morada':
      'Delete address',
  'Escolher morada':
      'Choose address',
  'As minhas moradas':
      'My addresses',
  'Ainda não tens moradas guardadas':
      'You have no saved addresses yet',
  'Preenche o rótulo e a morada.':
      'Fill in the label and address.',
  'Nova morada':
      'New address',
  'Editar morada':
      'Edit address',
  'Morada':
      'Address',
  'Seleccionar morada':
      'Select address',
  'Pesquisar morada':
      'Search address',
  'Gerir moradas':
      'Manage addresses',
  'Morada guardada':
      'Address saved',
  'Nenhuma morada guardada':
      'No saved address',
  'Indica o teu email.':
      'Enter your email.',
  'Indica a palavra-passe.':
      'Enter the password.',
  'Moradas':
      'Addresses',
  'À espera que o estafeta conclua a compra na loja…':
      'Waiting for the courier to finish the purchase at the store…',
  'Quando fizerem o 1º pedido (≥€20) entregue, cada um recebe 1000 Bora Tokens (≈€5).':
      'When they place their 1st delivered order (≥€20), you each get 1000 Bora Tokens (≈€5).',
  'Indica a nova palavra-passe.':
      'Enter the new password.',
  'Preenche as moradas de recolha e de entrega.':
      'Fill in the pickup and delivery addresses.',
  'Escolhe uma morada da lista de sugestões.':
      'Choose an address from the suggestions list.',
  'Morada de recolha':
      'Pickup address',
  'Pesquisar morada de recolha':
      'Search pickup address',
  'Experimenta outra palavra.':
      'Try another search term.',
  'Esta loja ainda não tem produtos.':
      'This store has no products yet.',
  'Não foi possível enviar a foto. Tenta outra vez.':
      'Could not send the photo. Please try again.',
  'Esta loja já não está disponível na Bora.':
      'This store is no longer available on Bora.',
  'Marcar de novo':
      'Book again',
  'Este serviço já não está disponível na Bora.':
      'This service is no longer available on Bora.',
  'Não foi possível abrir a marcação. Tenta outra vez.':
      'Could not open the booking. Please try again.',
  'Faltou um produto':
      'An item was missing',
  'Produto errado':
      'Wrong item',
  'Chegou frio ou danificado':
      'Arrived cold or damaged',
  'O pedido nunca chegou':
      'The order never arrived',
  'Outro problema':
      'Another problem',
  'Em análise':
      'Under review',
  'Resolvido':
      'Resolved',
  'Fechado':
      'Closed',
  'Recebido — vamos analisar':
      'Received — we will look into it',
  'Recebemos o teu relato. Vamos analisar e responder-te.':
      'We received your report. We will look into it and get back to you.',
  'Algum problema com o pedido?':
      'Any problem with the order?',
  '{0} · {1}\nEstado: {2}':
      '{0} · {1}\nStatus: {2}',
  'Reportar um problema':
      'Report a problem',
  'Escolhe o que aconteceu.':
      'Choose what happened.',
  'Não foi possível enviar. Tenta outra vez.':
      'Could not send. Please try again.',
  'O que aconteceu?':
      'What happened?',
  'Conta-nos mais (opcional)':
      'Tell us more (optional)',
  'Juntar uma foto (opcional)':
      'Add a photo (optional)',
  'Foto escolhida — trocar':
      'Photo chosen — change',
  'Tirar a foto':
      'Remove the photo',
  'O meu pedido Bora ({0}): {1}.':
      'My Bora order ({0}): {1}.',
  'O meu pedido Bora de {0} ({1}): {2}.':
      'My Bora order from {0} ({1}): {2}.',
  'Chegada prevista por volta das {0}.':
      'Expected arrival around {0}.',
  'Partilhar o seguimento':
      'Share tracking',
  // 04/10/2026 (checkout) — também em tool/l10n/traducoes/pt-en-10-checkout.json
  'Pagamento em dinheiro só até {0}. Este pedido fica em {1} €. Escolhe Cartão ou MBWay.':
      'Cash payment only up to {0}. This order comes to €{1}. Choose Card or MBWay.',
  'Pagamento em dinheiro só até {0}. Escolhe Cartão ou MBWay.':
      'Cash payment only up to {0}. Choose Card or MBWay.',
  'A loja está em pausa e não está a aceitar pedidos agora. Tenta daqui a pouco.':
      'The store is paused and not taking orders right now. Try again shortly.',
  'A loja está fechada agora. Tenta quando abrir.':
      'The store is closed right now. Try again when it opens.',
  'Esta loja não aceita "Ir buscar". Escolhe entrega.':
      "This store doesn't offer pick-up. Choose delivery.",
  '\nJá não podes reagendar esta marcação.':
      '\nYou can no longer reschedule this appointment.',
  '\nPodes reagendar mais 1 vez.':
      '\nYou can reschedule 1 more time.',
  '\nSaldo após: {0} €':
      '\nBalance after: €{0}',
  '   • €1 taxa de serviço Bora App.':
      '   • €1 Bora App service fee.',
  '   • €2 crédito para usar no restaurante.':
      '   • €2 credit to use at the restaurant.',
  ' e a ':
      ' and the ',
  ' · poupas €{0}':
      ' · you save €{0}',
  '+ Pagar com novo cartão':
      '+ Pay with a new card',
  '1 marca disponível':
      '1 brand available',
  '1000 tokens (≈€5) para ti + para o teu amigo':
      '1000 tokens (≈€5) for you + for your friend',
  '30-45 min':
      '30-45 min',
  '45 a 60 minutos':
      '45 to 60 minutes',
  '6 € até 4 km · +0,50 €/km acima':
      '6 € up to 4 km · +0,50 €/km beyond',
  '9XX XXX XXX':
      '9XX XXX XXX',
  '9XXXXXXXX':
      '9XXXXXXXX',
  'A Bora usa dados para te entregar o serviço: localização do estafeta, análise de uso da app e notificações de pedidos. Podes aceitar tudo, rejeitar, ou escolher o que preferes.':
      'Bora uses data to deliver the service to you: courier location, app usage analytics and order notifications. You can accept everything, reject, or choose what you prefer.',
  'A Lavagem Auto está fechada de momento.':
      'Car Wash is currently closed.',
  'A aguardar confirmação... {0} s':
      'Waiting for confirmation... {0} s',
  'A caminho da entrega':
      'On the way to delivery',
  'A carregar…':
      'Loading…',
  'A compra já foi feita pelo estafeta — a entrega vai continuar e não pode ser cancelada.':
      'The courier has already made the purchase — the delivery will continue and cannot be cancelled.',
  'A confirmar o pagamento… Se já confirmaste no MB Way, a corrida segue sozinha dentro de momentos.':
      'Confirming payment… If you have already confirmed in MB Way, the ride will continue on its own in a moment.',
  'A confirmar pagamento…':
      'Confirming payment…',
  'A corrida ainda não foi pedida e não foste cobrado. Queres tentar pagar outra vez?':
      'The ride has not been requested yet and you have not been charged. Do you want to try paying again?',
  'A corrida já não permite adicionar paradas.':
      'This ride no longer allows adding stops.',
  'A corrida já tinha terminado.':
      'The ride had already ended.',
  'A expirar':
      'Expiring',
  'A hora escolhida já passou. Escolhe outra.':
      'The time you chose has already passed. Pick another one.',
  'A hora final tem de ser depois da inicial.':
      'The end time must be after the start time.',
  'A lavagem está a decorrer.':
      'The wash is under way.',
  'A ligar-se ao motorista…':
      'Connecting to your driver…',
  'A limpeza já estava cancelada.':
      'The cleaning had already been cancelled.',
  'A limpeza tem de ser agendada com mais antecedência.':
      'The cleaning must be booked further in advance.',
  'A limpeza tem de ser agendada com pelo menos {0} h de antecedência.':
      'The cleaning must be booked at least {0} h in advance.',
  'A loja a preparar o pedido':
      'The store is preparing your order',
  'A loja aceitou — fica pronto em {0} min.':
      'The store accepted — ready in {0} min.',
  'A loja está aberta das {0}h às {1}h.':
      'The store is open from {0}h to {1}h.',
  'A minha Lavagem':
      'My Wash',
  'A minha Limpeza':
      'My Cleaning',
  'A nossa equipa':
      'Our team',
  'A nova palavra-passe tem de ser diferente da anterior.':
      'The new password must be different from the previous one.',
  'A obter a sua localização...':
      'Getting your location...',
  'A obter localização…':
      'Getting location…',
  'A obter morada…':
      'Getting address…',
  'A organizar o teu favor':
      'Organising your errand',
  'A preparar o seu pedido…':
      'Preparing your order…',
  'A processar':
      'Processing',
  'A procurar moradas…':
      'Searching addresses…',
  'A profissional leva':
      'The professional brings',
  'A que horas preferes? Se deixares vazio, ficas na fila para o dia todo.':
      'What time do you prefer? If you leave it empty, you stay in the queue for the whole day.',
  'A reenviar…':
      'Resending…',
  'A reserva foi cancelada por o pagamento não ter sido concluído a tempo. Não foste cobrado.':
      'The booking was cancelled because payment was not completed in time. You were not charged.',
  'A seguir escolhes como pagas: dinheiro ao motorista, cartão ou MB Way.':
      'Next you choose how to pay: cash to the driver, card or MB Way.',
  'A sessão de recuperação expirou. Peça uma nova ligação.':
      'The recovery session has expired. Please request a new link.',
  'A sua lavagem':
      'Your wash',
  'A tua app de entregas':
      'Your delivery app',
  'A tua candidatura está em análise. Avisamos-te assim que estiver decidida.':
      'Your application is under review. We will let you know as soon as it is decided.',
  'A tua casa a brilhar':
      'Your home sparkling',
  'A tua corrida':
      'Your ride',
  'A tua posição na fila é mostrada na app.':
      'Your position in the queue is shown in the app.',
  'A tua profissional':
      'Your professional',
  'A tua volta continua disponível — podes chamá-la quando quiseres.':
      'Your return trip is still available — you can call it whenever you want.',
  'A verificar disponibilidade…':
      'Checking availability…',
  'A volta já está paga no pacote — não pagas nada agora.':
      'The return trip is already paid in the package — you pay nothing now.',
  'A volta já está paga. Confirma de onde sais e para onde vais.':
      'The return trip is already paid. Confirm where you are leaving from and where you are going.',
  'Abre o MBWay e confirma para a corrida seguir.':
      'Open MBWay and confirm so the ride can go ahead.',
  'Abre o MBWay e confirma para adicionar a parada.':
      'Open MBWay and confirm to add the stop.',
  'Abre o MBWay e confirma para garantir a tua volta.':
      'Open MBWay and confirm to secure your return trip.',
  'Abrir rota':
      'Open route',
  'Aceitar tudo':
      'Accept all',
  'Aceito os ':
      'I accept the ',
  'Activa a localização nas definições para fazer pedidos':
      'Turn on location in settings to place orders',
  'Activa um aviso quando não houver mesa.':
      'Turn on an alert for when no table is available.',
  'Activar aviso':
      'Turn on alert',
  'Activo':
      'Active',
  'Adiciona Casa e Trabalho para escolheres mais rápido no checkout.':
      'Add Home and Work to choose faster at checkout.',
  'Adiciona a tua morada para vermos restaurantes e lojas perto de ti.':
      'Add your address so we can show restaurants and stores near you.',
  'Adiciona uma foto da encomenda — obrigatório.':
      'Add a photo of the parcel — required.',
  'Adicionado pelo estafeta · {0}':
      'Added by the courier · {0}',
  'Adicionar':
      'Add',
  'Adicionar ao calendário — em breve.':
      'Add to calendar — coming soon.',
  'Adicionar ao carrinho':
      'Add to cart',
  'Adicionar ao carrinho · {0} €':
      'Add to cart · €{0}',
  'Adicionar foto do que comprar (opcional)':
      'Add a photo of what to buy (optional)',
  'Adicionar parada':
      'Add stop',
  'Adicionar, editar ou eliminar':
      'Add, edit or delete',
  'Afinal o pagamento já entrou (ou está a ser confirmado) — a corrida segue.':
      'The payment has in fact gone through (or is being confirmed) — the ride continues.',
  'Agendar limpeza':
      'Book cleaning',
  'Agora não':
      'Not now',
  'Aguarda confirmação MBWay':
      'Waiting for MBWay confirmation',
  'Aguarda pagamento':
      'Awaiting payment',
  'Aguardando o estafeta concluir a compra na loja…':
      'Waiting for the courier to finish the purchase at the store…',
  'À espera da resposta do cliente…':
      'Waiting for the customer\'s reply…',
  'Ainda estamos a confirmar o pagamento. Vê o estado no ecrã da corrida — se o MB Way passou, ela segue sozinha.':
      'We are still confirming the payment. Check the status on the ride screen — if MB Way went through, it continues on its own.',
  'Ainda estás a tempo — o cancelamento é grátis.':
      'You are still in time — cancelling is free.',
  'Ainda ninguém aceitou, por isso não há qualquer custo.':
      'Nobody has accepted yet, so there is no cost at all.',
  'Ainda não começámos a procurar motorista — estamos à espera da confirmação do pagamento. Se já confirmaste, aparece dentro de momentos.':
      'We have not started looking for a driver yet — we are waiting for payment confirmation. If you have already confirmed, it will show up in a moment.',
  'Ainda não fazemos recolha nessa zona.':
      'We do not pick up in that area yet.',
  'Ainda não fizeste pedidos':
      'You have not placed any orders yet',
  'Ainda não foste cobrado e nenhum motorista foi chamado. Podes desistir sem custo.':
      'You have not been charged and no driver has been called. You can back out at no cost.',
  'Ainda não há casas de festa por aqui.':
      'There are no party venues around here yet.',
  'Ainda não há mensagens.\nEscreva a primeira aqui em baixo.':
      'No messages yet.\nWrite the first one below.',
  'Ainda não há serviços disponíveis\nVolta em breve!':
      'No services available yet\nCome back soon!',
  'Ainda não há sobremesas por aqui.':
      'There are no desserts around here yet.',
  'Ainda não recebemos a confirmação do pagamento. Vê o estado em "As minhas reservas" — se não concluíres em 15 minutos, cancelamos sozinhos e não és cobrado.':
      'We have not received payment confirmation yet. Check the status in "My bookings" — if you do not complete it within 15 minutes, we cancel it ourselves and you are not charged.',
  'Ainda não tem conta?':
      'Don\'t have an account yet?',
  'Ainda não tens cartões guardados':
      'You have no saved cards yet',
  'Ainda não tens corridas.':
      'You have no rides yet.',
  'Ainda não tens endereços guardados':
      'You have no saved addresses yet',
  'Ainda não tens marcações\nExplora serviços e marca a tua!':
      'You have no appointments yet\nExplore services and book yours!',
  'Ainda não tens reservas\nExplora restaurantes e reserva a tua mesa!':
      'You have no bookings yet\nExplore restaurants and book your table!',
  'Ainda não tens viagens marcadas.':
      'You have no scheduled trips.',
  'Ainda sem avaliações públicas.':
      'No public reviews yet.',
  'Ainda sem mensagens. Diz olá 👋':
      'No messages yet. Say hi 👋',
  'Ainda sem pedidos nesta loja':
      'No orders at this store yet',
  'Ainda sem talão. Aparece aqui quando o estafeta concluir a compra.':
      'No receipt yet. It appears here once the courier finishes the purchase.',
  'Ajuda-nos a melhorar a app.':
      'Helps us improve the app.',
  'Ajustes na carteira':
      'Wallet adjustments',
  'Alergénios':
      'Allergens',
  'Algo que o profissional deva saber...':
      'Anything the professional should know...',
  'Algo que o restaurante deva saber...':
      'Anything the restaurant should know...',
  'Alguns preços foram atualizados: {0}.':
      'Some prices were updated: {0}.',
  'Amigos que pediram':
      'Friends who ordered',
  'Antecedência mínima: {0} h.':
      'Minimum notice: {0} h.',
  'Análise de uso':
      'Usage analytics',
  'Apagar':
      'Delete',
  'Apagar conta':
      'Delete account',
  // Encerramento de conta (2026-09-07, missão ios-lancamento).
  'A conta NÃO foi apagada. O servidor não confirmou a eliminação. Fala connosco pelo suporte.':
      'Your account was NOT deleted. The server did not confirm the deletion. Please contact support.',
  'Ainda não dá para apagar':
      'Not possible to delete yet',
  'Entendi':
      'Got it',
  'Este valor não é devolvido nem transferido. Continuar?':
      'This amount is not refunded or transferred. Continue?',
  'O que desaparece: o teu nome, o teu contacto, a tua morada, as tuas fotos e o acesso a esta conta. Não voltas a poder entrar com este email.\n\nO que fica guardado: as faturas dos pedidos que já fizeste. A lei portuguesa obriga a guardá-las 10 anos, mas ficam sem o teu nome.\n\nQueres mesmo apagar?':
      'What disappears: your name, your contact details, your address, your photos and access to this account. You will not be able to sign in with this email again.\n\nWhat is kept: the invoices for orders you already placed. Portuguese law requires keeping them for 10 years, but they no longer carry your name.\n\nAre you sure you want to delete?',
  'Perder e apagar':
      'Forfeit and delete',
  'Vais perder isto':
      'You will lose this',
  'Apenas a equipa Bora vê. Não aparece no perfil público.':
      'Only the Bora team sees this. It does not appear on the public profile.',
  'Apenas no horário exacto.':
      'Only at the exact time.',
  'Apple Sign-In — em configuração.':
      'Apple Sign-In — being set up.',
  'Apresente este código no balcão':
      'Show this code at the counter',
  'Aprovar':
      'Approve',
  'Após esse limite, €3 não reembolsável (política do restaurante).':
      'After that limit, €3 is non-refundable (restaurant policy).',
  'Arrasta para ajustar a recolha':
      'Drag to adjust the pickup',
  'As limpezas estão temporariamente indisponíveis.':
      'Cleanings are temporarily unavailable.',
  'As minhas corridas':
      'My rides',
  'As minhas marcações':
      'My appointments',
  'As minhas reservas':
      'My bookings',
  'As palavras-passe não coincidem.':
      'The passwords do not match.',
  'As próximas limpezas desta série deixam de ser agendadas. A limpeza atual mantém-se.':
      'The next cleanings in this series will no longer be scheduled. The current cleaning stays.',
  'Assunto':
      'Subject',
  'Assunto obrigatório':
      'Subject required',
  'Ativar':
      'Turn on',
  'Ativar paragem em casa':
      'Turn on stop at home',
  'Ativas':
      'Active',
  'Atualizar':
      'Refresh',
  'Até 3 horas':
      'Up to 3 hours',
  'Até 50% desconto no checkout':
      'Up to 50% off at checkout',
  'Até 50% desconto no checkout · ≈{0} €':
      'Up to 50% off at checkout · ≈€{0}',
  'Autorizar':
      'Authorise',
  'Autorizar compra maior?':
      'Authorise a larger purchase?',
  'Avaliar':
      'Rate',
  'Avaliar a profissional':
      'Rate the professional',
  'Avaliar viagem':
      'Rate trip',
  'Avaliação':
      'Rating',
  'Avaliação enviada mais tarde.':
      'Rating will be sent later.',
  'Avaliação privada':
      'Private rating',
  'Avaliações de {0}':
      'Reviews of {0}',
  'Avisamos-te se uma mesa ficar disponível.':
      'We will let you know if a table becomes available.',
  'Avisar se vagar':
      'Notify me',
  'Avisar-me se vagar':
      'Notify me if free',
  'Aviso activado! Avisamos-te se vagar.':
      'Alert on! We will let you know if one frees up.',
  'Aviso cancelado.':
      'Alert cancelled.',
  'Aviso expira 24h antes do horário escolhido.':
      'The alert expires 24h before the chosen time.',
  'Avisos de pedidos, entregas e reservas.':
      'Alerts about orders, deliveries and bookings.',
  'Açaí, gelados e doces. Entrega normal, na hora.':
      'Açaí, ice cream and sweets. Normal delivery, right away.',
  'BLOQUEADO — regulariza para fazeres pedidos':
      'BLOCKED — settle up to place orders',
  'BORA APP':
      'BORA APP',
  'Barbearia':
      'Barbershop',
  'Barbearia e outros serviços':
      'Barbershop and other services',
  'Base':
      'Base',
  'Beleza':
      'Beauty',
  'Bem-vindo à Bora':
      'Welcome to Bora',
  'Bloqueado':
      'Blocked',
  'Boa viagem! O valor final é calculado pela distância real.':
      'Have a good trip! The final amount is calculated from the actual distance.',
  'Bora IA — assistente':
      'Bora AI — assistant',
  'Bora Motorista':
      'Bora Driver',
  'Bora Tokens':
      'Bora Tokens',
  'Buscar no menu...':
      'Search the menu...',
  'Escreve mais letras para ver todos os produtos.':
      'Type more letters to see all products.',
  'Buscar produtos...':
      'Search products...',
  'COBERTO PELO PLANO — não cobrar':
      'COVERED BY THE PLAN — do not charge',
  'COBRAR EM DINHEIRO: {0}€{1}':
      'CHARGE IN CASH: {0}€{1}',
  'Calendário':
      'Calendar',
  'Cancelada':
      'Cancelled',
  'Cancelada (reembolso a processar)':
      'Cancelled (refund processing)',
  'Cancelada (reembolso)':
      'Cancelled (refunded)',
  'Cancelada (sem reembolso)':
      'Cancelled (no refund)',
  'Cancelada pela Bora':
      'Cancelled by Bora',
  'Cancelada pelo restaurante':
      'Cancelled by the restaurant',
  'Cancelada por si':
      'Cancelled by you',
  'Canceladas':
      'Cancelled',
  'Cancelado':
      'Cancelled',
  'Cancelado (reembolso a processar)':
      'Cancelled (refund processing)',
  'Cancelado. Saldo disponível imediatamente.':
      'Cancelled. Balance available immediately.',
  'Cancelamento':
      'Cancellation',
  'Cancelamento grátis (dentro dos primeiros {0} min).':
      'Free cancellation (within the first {0} min).',
  'Cancelamento grátis — ainda dentro do tempo de cortesia{0}.':
      'Free cancellation — still within the courtesy window{0}.',
  'Cancelamento grátis.':
      'Free cancellation.',
  'Cancelamento: grátis até 24 h antes · 50% entre 24 h e 2 h · 100% a menos de 2 h.':
      'Cancellation: free up to 24 h before · 50% between 24 h and 2 h · 100% under 2 h.',
  'Cancelar':
      'Cancel',
  'Cancelar (grátis)':
      'Cancel (free)',
  'Cancelar (posso perder €{0})':
      'Cancel (I may lose €{0})',
  'Cancelar a lavagem?':
      'Cancel the wash?',
  'Cancelar a reserva?':
      'Cancel the booking?',
  'Cancelar aviso':
      'Cancel alert',
  'Cancelar aviso?':
      'Cancel alert?',
  'Cancelar com reembolso':
      'Cancel with refund',
  'Cancelar corrida':
      'Cancel ride',
  'Cancelar corrida?':
      'Cancel ride?',
  'Cancelar lavagem':
      'Cancel wash',
  'Cancelar limpeza':
      'Cancel cleaning',
  'Cancelar limpeza?':
      'Cancel cleaning?',
  'Cancelar marcação':
      'Cancel appointment',
  'Cancelar marcação?':
      'Cancel appointment?',
  'Cancelar pedido':
      'Cancel order',
  'Cancelar reserva':
      'Cancel booking',
  'Cancelar reserva?':
      'Cancel booking?',
  'Candidata-te':
      'Apply',
  'Candidatura em análise pela equipa Bora.':
      'Application under review by the Bora team.',
  'Carrinho':
      'Cart',
  'Carrinho activo':
      'Active cart',
  'Carteira':
      'Wallet',
  'Carteira em dívida (saldo {0}). Paga com Cartão ou MBWay para liquidar automaticamente.':
      'Wallet in debt (balance {0}). Pay by Card or MBWay to settle it automatically.',
  'Carteira em dívida grave. Liquide para fazer novos pedidos.':
      'Wallet seriously in debt. Settle up to place new orders.',
  'Cartão':
      'Card',
  'Cartão (Stripe)':
      'Card (Stripe)',
  'Cartão e MB WAY ainda não disponíveis nesta categoria. Pode pagar em dinheiro na entrega.':
      'Card and MB WAY are not available in this category yet. You can pay cash on delivery.',
  'Cartão e MB Way ficam disponíveis brevemente — usa dinheiro.':
      'Card and MB Way will be available shortly — use cash.',
  'Cartão removido.':
      'Card removed.',
  'Cartões guardados':
      'Saved cards',
  'Cartões guardados para pagar num toque':
      'Saved cards to pay in one tap',
  'Casa':
      'Home',
  'Casa, Trabalho e outros':
      'Home, Work and others',
  'Casa, Trabalho, Casa dos pais...':
      'Home, Work, Parents\' house...',
  'Categoria':
      'Category',
  'Categorias':
      'Categories',
  'Centralizar mapa':
      'Centre map',
  'Chamar a minha volta':
      'Call my return trip',
  'Chamar a volta':
      'Call return trip',
  'Chat':
      'Chat',
  'Chat c/ Cliente · {0}':
      'Chat w/ Customer · {0}',
  'Chat c/ Estafeta · {0}':
      'Chat w/ Courier · {0}',
  'Chat c/ Restaurante · {0}':
      'Chat w/ Restaurant · {0}',
  'Chat · {0}':
      'Chat · {0}',
  'Chega daqui a ~{0} min (por volta das {1}:{2}).':
      'Arrives in ~{0} min (around {1}:{2}).',
  'Chegada ao destino em ~{0} min':
      'Arrival at destination in ~{0} min',
  'Chegada confirmada. O parceiro foi avisado.':
      'Arrival confirmed. The partner has been notified.',
  'Chegas ao destino em ~{0} min':
      'You arrive at your destination in ~{0} min',
  'Chegou':
      'Arrived',
  'Cidade':
      'City',
  'Cliente':
      'Customer',
  'Com recorrência tens desconto e tentamos sempre a mesma profissional.':
      'With a recurring booking you get a discount and we always try to send the same professional.',
  'Comentário (opcional)':
      'Comment (optional)',
  'Como a compra é mais de €40, eu passo primeiro em tua casa para levantar o dinheiro. Fica mais seguro para os dois 🙂\n\nVais pagar mais €2 pela paragem.':
      'As the purchase is over €40, I will stop by your place first to collect the cash. It is safer for both of us 🙂\n\nYou will pay €2 extra for the stop.',
  'Como a compra é mais de €40, passo em tua casa para levantar o dinheiro. +€2.':
      'As the purchase is over €40, I will stop by your place to collect the cash. +€2.',
  'Como chegar':
      'Directions',
  'Como correu a limpeza?':
      'How did the cleaning go?',
  'Como correu?':
      'How did it go?',
  'Como ficou':
      'How it turned out',
  'Como foi o motorista?':
      'How was the driver?',
  'Como funciona':
      'How it works',
  'Como funciona "Avisar-me se vagar"':
      'How "Notify me if one frees up" works',
  'Como funciona a fila de espera':
      'How the waiting list works',
  'Como funciona o pré-pagamento':
      'How prepayment works',
  'Como o carro estava na recolha':
      'How the car looked at pickup',
  'Como podemos ajudar?':
      'How can we help?',
  'Como queres entrar?':
      'How do you want to sign in?',
  'Como queres fazer o pedido?':
      'How do you want to place the order?',
  'Como queres o reembolso?':
      'How do you want the refund?',
  'Como queres pagar a limpeza?':
      'How do you want to pay for the cleaning?',
  'Como queres receber o reembolso de €{0}?':
      'How do you want to receive the €{0} refund?',
  'Compra (estimada)':
      'Purchase (estimated)',
  'Compra acima de €40':
      'Purchase over €40',
  'Compra detalhada':
      'Itemised purchase',
  'Compra estimada na loja':
      'Estimated purchase',
  'Compra maior autorizada. O estafeta vai prosseguir.':
      'Larger purchase authorised. The courier will carry on.',
  'Comprar por categoria':
      'Shop by category',
  'Concluída':
      'Completed',
  'Configura como recebes pelo Bora':
      'Set up how you get paid by Bora',
  'Confirma a tua identidade para ativar o login com biometria':
      'Confirm your identity to turn on biometric sign-in',
  'Confirma na app MB WAY':
      'Confirm in the MB WAY app',
  'Confirma o pagamento':
      'Confirm the payment',
  'Confirma para libertar o pagamento à profissional. Sem confirmação, é confirmada automaticamente em 24 h.':
      'Confirm to release payment to the professional. Without confirmation, it is confirmed automatically in 24 h.',
  'Confirmada':
      'Confirmed',
  'Confirmado':
      'Confirmed',
  'Confirmar':
      'Confirm',
  'Confirmar cancelamento':
      'Confirm cancellation',
  'Confirmar limpeza concluída':
      'Confirm cleaning completed',
  'Confirmar pagamento':
      'Confirm payment',
  'Confirmar palavra-passe':
      'Confirm password',
  'Confirmar reserva':
      'Confirm booking',
  'Confirmar · pagar em dinheiro':
      'Confirm · pay cash',
  'Confirme para fechar o pedido.':
      'Confirm to close the order.',
  'Alergénios: contacta a loja antes de pagar.':
      'Allergens: contact the store before paying.',
  'Há pratos sem a lista dos 14 alergénios. Se tens alergias ou intolerâncias, confirma com a loja antes de pagar.':
      'Some dishes do not list the 14 allergens. If you have allergies or intolerances, check with the store before paying.',
  'Consulte o estabelecimento para informações sobre alergénios.':
      'Ask the establishment for allergen information.',
  'Conta apagada.':
      'Account deleted.',
  'Conta criada com sucesso. Já pode entrar.':
      'Account created successfully. Please sign in.',
  'Conta criada!':
      'Account created!',
  'Continuar':
      'Continue',
  'Continuar a aguardar':
      'Keep waiting',
  'Continuar com Apple':
      'Continue with Apple',
  'Continuar com Google':
      'Continue with Google',
  'Continuar para pagamento':
      'Continue to payment',
  'Convertido':
      'Converted',
  'Convidar amigos':
      'Invite friends',
  'Convite Bora App':
      'Bora App invitation',
  'Convites enviados':
      'Invitations sent',
  'Convites expiram após 30 dias. Pedido mínimo €20.':
      'Invitations expire after 30 days. Minimum order €20.',
  'Convites recentes':
      'Recent invitations',
  'Copiar':
      'Copy',
  'Cor (opcional)':
      'Colour (optional)',
  'Corresponde ao valor total da corrida.':
      'Matches the total amount of the ride.',
  'Correu tudo bem?':
      'Did everything go well?',
  'Corrida cancelada. Não foste cobrado.':
      'Ride cancelled. You were not charged.',
  'Corrida do plano — só pagas o excesso: {0} km acima de {1} = €{2}':
      'Plan ride — you only pay the excess: {0} km above {1} = €{2}',
  'Corridas incluídas por dia a partir de €3. Vê e adere.':
      'Rides included per day from €3. Take a look and join.',
  'Credenciais inválidas.':
      'Invalid credentials.',
  'Criar conta':
      'Create account',
  'Crédito por items indisponíveis':
      'Credit for unavailable items',
  'Curbside · {0}':
      'Curbside · {0}',
  'Custo de cancelamento: €{0}':
      'Cancellation cost: €{0}',
  'Código':
      'Code',
  'Código copiado!':
      'Code copied!',
  'Código de convite (opcional)':
      'Invitation code (optional)',
  'Código de convite inválido ou expirado — conta criada à mesma.':
      'Invitation code invalid or expired — account created anyway.',
  'Código de entrega':
      'Delivery code',
  'Código do pedido':
      'Order code',
  'Código expirado — conta criada à mesma.':
      'Code expired — account created anyway.',
  'Código expirado.':
      'Code expired.',
  'Código inválido.':
      'Invalid code.',
  'Código já não está activo — conta criada à mesma.':
      'Code is no longer active — account created anyway.',
  'Código já não está activo.':
      'Code is no longer active.',
  'Código não encontrado — conta criada à mesma.':
      'Code not found — account created anyway.',
  'Código postal':
      'Postcode',
  'Código reenviado por notificação.':
      'Code resent by notification.',
  'Código: {0} — Mostre ao estafeta na entrega.':
      'Code: {0} — Show it to the courier on delivery.',
  'Códigos':
      'Codes',
  'Das':
      'From',
  'Data':
      'Date',
  'Data e hora':
      'Date and time',
  'De momento não há motoristas disponíveis. Podes tentar novamente.':
      'There are no drivers available right now. You can try again.',
  'De onde sais':
      'Where from',
  'De volta ao cartão (~5 dias úteis)':
      'Back to the card (~5 business days)',
  'Defina a nova palavra-passe da sua conta Bora. Mínimo 6 caracteres.':
      'Set the new password for your Bora account. Minimum 6 characters.',
  'Demo accounts não podem fazer upload de foto. Cria uma conta real.':
      'Demo accounts cannot upload a photo. Create a real account.',
  'Demora 5-10 dias úteis a aparecer no cartão.':
      'It takes 5-10 business days to show up on the card.',
  'Desconto':
      'Discount',
  'Desconto (tokens)':
      'Discount (tokens)',
  'Desconto recorrência':
      'Recurring discount',
  'Descreve o favor':
      'Describe the errand',
  'Descreve o motivo (opcional)':
      'Describe the reason (optional)',
  'Desistir da corrida?':
      'Give up on the ride?',
  'Destino':
      'Destination',
  'Destino da volta':
      'Return trip destination',
  'Detalhe do preço':
      'Price breakdown',
  'Detalhes':
      'Details',
  'Detalhes (opcionais)':
      'Details (optional)',
  'Detalhes da reserva':
      'Booking details',
  'Dia todo':
      'All day',
  'Dinheiro':
      'Cash',
  'Dinheiro (no local)':
      'Cash (on site)',
  'Disponível: {0} €':
      'Available: €{0}',
  'Distância extra':
      'Extra distance',
  'Diz quanto dinheiro o estafeta leva de tua casa (valor acima de €0).':
      'Say how much cash the courier takes from your place (amount above €0).',
  'Duração':
      'Duration',
  'Dívida anterior':
      'Previous debt',
  'Dívida menor que €0.50 — será cobrada no próximo pedido.':
      'Debt under €0.50 — it will be charged on the next order.',
  'Dívida paga! Tens €{0} em saldo.':
      'Debt paid! You have €{0} in balance.',
  'EX: BORA2026':
      'E.G.: BORA2026',
  'Ecrã bloqueado, notificações, bateria':
      'Lock screen, notifications, battery',
  'Editar':
      'Edit',
  'Eles registam-se na app com o teu código.':
      'They sign up in the app with your code.',
  'Eliminar':
      'Delete',
  'Eliminar "{0}"?':
      'Delete "{0}"?',
  'Eliminar endereço':
      'Delete address',
  'Em breve':
      'Coming soon',
  'Em promoção':
      'On offer',
  'Email':
      'Email',
  'Email inválido.':
      'Invalid email.',
  'Encomenda para {0} às {1}':
      'Order for {0} at {1}',
  'Encomendas com {0} dia de antecedência · itens "Na hora" saem já':
      'Orders with {0} day\'s notice · "Right away" items go out immediately',
  'Endereço':
      'Address',
  'Endereço de entrega':
      'Delivery address',
  'Falta a morada de entrega. Volta atrás e escolhe uma morada.':
      'Delivery address not set. Go back and select an address.',
  'Endereço de recolha':
      'Pickup address',
  'Endereço guardado':
      'Address saved',
  'Endereços':
      'Addresses',
  'Entra com a digital ou rosto, sem palavra-passe':
      'Sign in with your fingerprint or face, no password',
  'Entra na Bora com a tua digital ou rosto':
      'Sign in to Bora with your fingerprint or face',
  'Entrar':
      'Sign in',
  'Entrar com biometria':
      'Sign in with biometrics',
  'Entrar com biometria?':
      'Sign in with biometrics?',
  'Entrar com outra conta':
      'Sign in with another account',
  'Entrar fila de espera':
      'Join waiting list',
  'Entrar na fila':
      'Join the queue',
  'Entrar na fila de espera':
      'Join the waiting list',
  'Entre com a sua conta de cliente':
      'Sign in with your customer account',
  'Entre como cliente':
      'Sign in as a customer',
  'Entrega':
      'Delivery',
  'Entrega (takeaway)':
      'Delivery (takeaway)',
  'Entrega em':
      'Deliver to',
  'Entrega em apartamento':
      'Delivery to the apartment',
  'Entrega em apartamento solicitada — bónus +€1 para o estafeta.':
      'Apartment delivery requested — +€1 bonus for the courier.',
  'Entrega não disponível. Máximo {0} km.':
      'Delivery not available. Maximum {0} km.',
  'Entrega: ':
      'Delivery: ',
  'Entregar no apartamento (+1,50 €)':
      'Deliver to the apartment (+€1.50)',
  'Entregar, fazer corridas, limpezas ou lavagens':
      'Deliver, drive, clean or wash',
  'Entregar, fazer limpezas ou lavagens': 'Deliver, clean or wash',
  'Entregas rápidas\ne seguras':
      'Fast and safe\ndeliveries',
  'Entregas rápidas em Portugal':
      'Fast deliveries in Portugal',
  'Enviar':
      'Send',
  'Enviar Encomenda':
      'Send Parcel',
  'Enviar avaliação':
      'Submit review',
  'Enviar email':
      'Send email',
  'Enviar email ao suporte':
      'Email support',
  'Enviar ligação':
      'Send link',
  'Enviámos um pedido de {0} para o teu MB WAY. Aprova-o para confirmar a reserva.':
      'We sent a request for {0} to your MB WAY. Approve it to confirm the booking.',
  'Enviámos um pedido de {0} € para o teu MB WAY. Aprova-o para confirmar a lavagem.':
      'We sent a request for {0} € to your MB WAY. Approve it to confirm the wash.',
  'Enviámos um pedido de €{0} para o teu telemóvel.\nAbre o MBWay e confirma para ativar o plano.':
      'We sent a request for €{0} to your phone.\nOpen MBWay and confirm to activate the plan.',
  'Enviámos um pedido de {0} € para o teu telemóvel.\nAbre o MBWay e confirma.':
      'We sent a request for €{0} to your phone.\nOpen MBWay and confirm.',
  'Enviámos um pedido de €{0} para o teu telemóvel.\n{1}':
      'We sent a request for €{0} to your phone.\n{1}',
  'Erro a enviar foto: {0}':
      'Error uploading photo: {0}',
  'Erro a gravar avaliação: {0}':
      'Error saving review: {0}',
  'Erro ao abrir calendário. Tenta de novo.':
      'Error opening the calendar. Try again.',
  'Erro ao apagar conta: {0}':
      'Error deleting account: {0}',
  'Erro ao cancelar: {0}':
      'Error cancelling: {0}',
  'Erro ao criar o pedido. Verifica a ligação e tenta de novo.':
      'Error creating the order. Check your connection and try again.',
  'Não foi possível enviar a foto. Tente outra vez.':
      'Could not send the photo. Try again.',
  'Erro ao iniciar pagamento. Verifica a ligação e tenta de novo.\n({0})':
      'Error starting payment. Check your connection and try again.\n({0})',
  'Erro ao remover foto: {0}':
      'Error removing photo: {0}',
  'Erro ao responder substituição':
      'Error replying about the replacement',
  'Erro ao seleccionar imagem: {0}':
      'Error selecting image: {0}',
  'Erro de comunicação. Tenta novamente.':
      'Connection error. Try again.',
  'Erro de sessão. Verifica a ligação à internet e tenta de novo.':
      'Session error. Check your internet connection and try again.',
  'Erro interno: pedido criado mas ID não disponível.':
      'Internal error: order created but ID not available.',
  'Erro: {0}':
      'Error: {0}',
  'Escolha o método de pagamento':
      'Choose the payment method',
  'Escolha o serviço. O preço já inclui a recolha e a entrega.':
      'Choose the service. The price already includes pickup and delivery.',
  'Escolha uma palavra-passe mais forte (mínimo 6 caracteres).':
      'Choose a stronger password (minimum 6 characters).',
  'Escolhe Normal se não tens pressa.':
      'Choose Normal if you are not in a hurry.',
  'Escolhe a data e hora da limpeza.':
      'Choose the date and time of the cleaning.',
  'Escolhe a hora':
      'Choose the time',
  'Escolhe a hora da entrega':
      'Choose the delivery time',
  'Escolhe até {0}':
      'Choose up to {0}',
  'Escolhe de onde sais na lista de sugestões.':
      'Choose where you are leaving from in the suggestion list.',
  'Escolhe o destino':
      'Choose the destination',
  'Escolhe o destino na lista de sugestões.':
      'Choose the destination in the suggestion list.',
  'Escolhe o destino para ver o preço do pacote.':
      'Choose the destination to see the package price.',
  'Escolhe o dia':
      'Choose the day',
  'Escolhe o dia e a hora. Procuramos motorista com antecedência e avisamos-te assim que estiver confirmado.':
      'Choose the day and time. We look for a driver in advance and let you know as soon as it is confirmed.',
  'Escolhe o método de pré-pagamento.':
      'Choose the prepayment method.',
  'Escolhe o que queres fazer. Podes fazer mais do que uma coisa — é a mesma conta, e os teus dados só se preenchem uma vez.':
      'Choose what you want to do. You can do more than one thing — it is the same account, and your details are filled in only once.',
  'Escolhe onde o motorista deve passar a caminho do destino.':
      'Choose where the driver should stop on the way to the destination.',
  'Escolhe primeiro o dia.':
      'Choose the day first.',
  'Escolhe um restaurante para reservar mesa.':
      'Choose a restaurant to book a table.',
  'Escolhe {0}':
      'Choose {0}',
  'Escolhe {0} a {1}':
      'Choose {0} to {1}',
  'Escolher da galeria':
      'Choose from gallery',
  'Escolher data e hora':
      'Choose date and time',
  'Escolher dia':
      'Choose day',
  'Escolher dia e hora':
      'Choose day and time',
  'Escolher hora':
      'Choose time',
  'Escolher profissional':
      'Choose professional',
  'Escolher serviço':
      'Choose service',
  'Escolheste {0} de {1}':
      'You chose {0} of {1}',
  'Escreva a matrícula':
      'Enter the number plate',
  'Escreva a morada onde está o carro':
      'Enter the address where the car is',
  'Escreva a sua mensagem':
      'Write your message',
  'Escreva o seu telemóvel':
      'Enter your mobile number',
  'Escreva uma mensagem...':
      'Write a message...',
  'Escreve a rua e o número.':
      'Enter the street and number.',
  'Escreve a tua dúvida...':
      'Write your question...',
  'Escreve a tua dúvida…':
      'Write your question…',
  'Escreve a tua morada para veres as lojas e entregas perto de ti.':
      'Enter your address to see the stores and deliveries near you.',
  'Escreve uma mensagem…':
      'Write a message…',
  'Esqueceu-se da palavra-passe?':
      'Forgot your password?',
  'Esqueci-me da palavra-passe':
      'I forgot my password',
  'Essa hora está demasiado em cima. Marca com pelo menos {0} minutos de antecedência.':
      'That time is too soon. Book at least {0} minutes in advance.',
  'Essa hora já passou. Escolha outra.':
      'That time has already passed. Choose another one.',
  'Essa profissional já não está disponível — escolhe outra.':
      'That professional is no longer available — choose another one.',
  'Esta conta tem mais do que um perfil no Bora. Depois dá para trocar em Perfil, sem sair da conta.':
      'This account has more than one profile in Bora. You can switch later in Profile, without signing out.',
  'Esta corrida foi paga no cartão. A parada é cobrada agora — só é adicionada depois de o pagamento passar.':
      'This ride was paid by card. The stop is charged now — it is only added once the payment goes through.',
  'Esta corrida foi paga por MB Way. A parada é cobrada agora — só é adicionada depois de confirmares no MB Way.':
      'This ride was paid by MB Way. The stop is charged now — it is only added once you confirm in MB Way.',
  'Esta ligação expirou ou já foi utilizada. As ligações de recuperação são válidas durante 1 hora e só podem ser usadas uma vez.':
      'This link has expired or has already been used. Recovery links are valid for 1 hour and can only be used once.',
  'Esta ligação expirou ou já foi utilizada. Peça um email novo para redefinir a palavra-passe.':
      'This link has expired or has already been used. Request a new email to reset your password.',
  'Esta ligação expirou. As ligações de recuperação são válidas durante 1 hora — peça uma nova.':
      'This link has expired. Recovery links are valid for 1 hour — request a new one.',
  'Esta ligação já não pode ser usada. Peça uma nova ligação para redefinir a palavra-passe.':
      'This link can no longer be used. Request a new link to reset your password.',
  'Esta ligação não é válida. Peça uma nova ligação para redefinir a palavra-passe.':
      'This link is not valid. Request a new link to reset your password.',
  'Estabelecimento':
      'Establishment',
  'Estado do pedido':
      'Order status',
  'Estafeta':
      'Courier',
  'Estafeta a caminho da tua morada':
      'Courier on the way to your address',
  'Estafeta a caminho da tua casa':
      'Courier on the way to your place',
  'Estafeta a caminho {0}':
      'Courier on the way {0}',
  // M7 (08/11/2026): paridade Bora Motorista → entregas (order_tracking_screen).
  'Estafeta já chegou para levantar o pedido':
      'Your courier has arrived to pick up the order',
  'às {0}':
      'at {0}',
  'Estafeta a tratar do teu favor':
      'Courier handling your errand',
  'Estafeta entrega rápida':
      'Courier delivers fast',
  'Estafeta {0}':
      'Courier {0}',
  'Estamos a procurar um lavador perto de si.':
      'We are looking for a washer near you.',
  'Este código atingiu o limite de utilizações — conta criada à mesma.':
      'This code has reached its usage limit — account created anyway.',
  'Este código atingiu o limite de utilizações.':
      'This code has reached its usage limit.',
  'Este favor inclui uma compra?':
      'Does this errand include a purchase?',
  'Este pedido ainda não foi pago por {0}.':
      'This order has not been paid by {0} yet.',
  'Este pedido foi cancelado.':
      'This order was cancelled.',
  'Este pedido já não pode ser cancelado.':
      'This order can no longer be cancelled.',
  'Este prestador ainda não tem serviços.':
      'This provider has no services yet.',
  'Este restaurante ainda não adicionou itens ao menu.':
      'This restaurant has not added any menu items yet.',
  'Este restaurante pode não aceitar reservas a {0}':
      'This restaurant may not accept bookings on {0}',
  'Estou aqui':
      'I am here',
  'Está tudo certo — fechar pedido':
      'Everything is right — close order',
  'Estás na fila! Posição #{0}.':
      'You are in the queue! Position #{0}.',
  'Etiquetas rápidas':
      'Quick labels',
  'Ex.: 15':
      'E.g.: 15',
  'Ex.: Farmácia Holon ou uma morada':
      'E.g.: Farmácia Holon or an address',
  'Ex.: Vai à Farmácia Holon na Sé e compra Ben-u-ron 1g':
      'E.g.: Go to Farmácia Holon in Sé and buy Ben-u-ron 1g',
  'Ex.: comprar algo na loja':
      'E.g.: buy something at the store',
  'Ex.: espero à porta, levo mala grande, cadeira de bebé':
      'E.g.: I will wait at the door, I have a big suitcase, baby seat',
  'Ex.: garagem do prédio, chave com o porteiro':
      'E.g.: building garage, key with the doorman',
  'Ex.: tenho um cão, atenção à cozinha, campainha B…':
      'E.g.: I have a dog, mind the kitchen, doorbell B…',
  'Ex: BORA-ABC-1234':
      'E.g.: BORA-ABC-1234',
  'Expira em {0}h {1}m':
      'Expires in {0}h {1}m',
  'Expira em {0}m':
      'Expires in {0}m',
  'Expirado':
      'Expired',
  'Explora os restaurantes e lojas disponíveis na tua área.':
      'Explore the restaurants and stores available in your area.',
  'Extrato':
      'Statement',
  'Facebook':
      'Facebook',
  'Falar com Bora IA':
      'Talk to Bora AI',
  'Falar com humano':
      'Talk to a human',
  'Falar com o Estafeta':
      'Talk to the Courier',
  'Falar com o Restaurante':
      'Talk to the Restaurant',
  'Falta a matrícula do carro.':
      'The car\'s number plate is missing.',
  'Falta o pagamento':
      'Payment missing',
  'Falta o seu contacto':
      'Your contact details are missing',
  'Falta o seu contacto para concluir':
      'Your contact details are needed to finish',
  'Falta o seu telemóvel.':
      'Your mobile number is missing.',
  'Faltam dados. Volta atrás e completa a marcação.':
      'Details are missing. Go back and complete the booking.',
  'Faltam menos de {0} horas para a viagem. Pode haver uma taxa de cancelamento.':
      'There are less than {0} hours to the trip. A cancellation fee may apply.',
  'Faltam {0} € para evitar a taxa de pedido pequeno':
      '{0} € to go to avoid the small order fee',
  'Faltam {0} € para a entrega grátis': '{0} € to go for free delivery',
  'Desconto de tokens': 'Token discount',
  'Enviámos um novo pedido MB Way. Tens poucos minutos para o aprovar na app MB Way.':
      'We sent a new MB Way request. You have a few minutes to approve it in the MB Way app.',
  'Já tens um pedido MB Way à espera. Aprova-o na app MB Way.':
      'You already have an MB Way request waiting. Approve it in the MB Way app.',
  'A diferença já está paga.':
      'The difference is already paid.',
  'Não foi possível enviar o pedido MB Way. Tenta outra vez daqui a pouco.':
      'Could not send the MB Way request. Try again in a moment.',
  'Falta pagar {0} € da compra do teu Favor: o estafeta comprou acima do orçado. O pedido MB Way expirou.':
      '{0} € of your Favour purchase is still to pay: the courier bought above the estimate. The MB Way request expired.',
  'Falta pagar {0} € da compra do teu Favor. Enviámos um pedido MB Way: aprova-o na app MB Way, tens poucos minutos.':
      '{0} € of your Favour purchase is still to pay. We sent an MB Way request: approve it in the MB Way app, you have a few minutes.',
  'Pagar a diferença':
      'Pay the difference',
  'Prémio Bora Todo Dia': 'Bora Every Day prize',
  'Faltam {0} € para usares o teu prémio de {1} €': '{0} € to go to use your {1} € prize',
  'Prémio Bora Todo Dia: menos {0} € neste pedido.': 'Bora Every Day prize: {0} € off this order.',
  'Entrega grátis': 'Free delivery',
  'Faltam {0}h para a marcação (mais de 24 horas).\n\nRegra: reembolso TOTAL de {1} de €{2} (5–10 dias úteis no cartão).':
      'There are {0}h to the appointment (more than 24 hours).\n\nRule: FULL refund of {1} of €{2} (5–10 business days on the card).',
  'Faltam {0}h para a marcação (menos de 24 horas).\n\nRegra: {1} de €{2} NÃO é reembolsado.':
      'There are {0}h to the appointment (less than 24 hours).\n\nRule: {1} of €{2} is NOT refunded.',
  'Faltam {0}h. Reembolso de {1} em 5–10 dias.':
      '{0}h to go. Refund of {1} in 5–10 days.',
  'Faltou':
      'Missing',
  'Farmácia':
      'Pharmacy',
  'Farmácias':
      'Pharmacies',
  'Favor':
      'Errand',
  'Fechar':
      'Close',
  'Festas':
      'Parties',
  'Fila de espera':
      'Waiting list',
  'Fila de espera e avisos':
      'Waiting list and alerts',
  'Finalizar pedido':
      'Place order',
  'Flexibilidade: {0} min':
      'Flexibility: {0} min',
  'Foi adicionado ao seu saldo livre (Carteira).':
      'It was added to your free balance (Wallet).',
  'Foto da encomenda (obrigatória)':
      'Photo of the parcel (required)',
  'Foto de perfil actualizada.':
      'Profile photo updated.',
  'Foto removida.':
      'Photo removed.',
  'Frescura garantida':
      'Freshness guaranteed',
  'Galeria':
      'Gallery',
  'Ganhaste {0} Bora Tokens (≈{1})! Já estão na tua conta.':
      'You earned {0} Bora Tokens (≈{1})! They are already in your account.',
  'Garantir a volta':
      'Secure the return trip',
  'Garantir ida e volta · €{0}':
      'Secure round trip · €{0}',
  'Gere as tuas limpezas e disponibilidade':
      'Manage your cleanings and availability',
  'Gerir endereços':
      'Manage addresses',
  'Gerir preferências':
      'Preferences',
  'Google Sign-In — em configuração.':
      'Google Sign-In — being set up.',
  'Gorjeta':
      'Tip',
  'Gorjeta (opcional)':
      'Tip (optional)',
  'Sem gorjeta':
      'No tip',
  'Queres deixar uma gorjeta ao motorista?':
      'Would you like to tip your driver?',
  'A gorjeta vai toda para o estafeta e é cobrada à parte.':
      'The whole tip goes to the courier and is charged separately.',
  'Gorjetas (últimos 30 dias)':
      'Tips (last 30 days)',
  'corrida':
      'ride',
  'entrega':
      'delivery',
  'dinheiro':
      'cash',
  'A loja está a preparar o teu pedido — pronto por volta das {0}.':
      'The store is preparing your order — ready around {0}.',
  'Grupos grandes':
      'Large groups',
  'Grátis':
      'Free',
  'Grátis — volta incluída no pacote':
      'Free — return trip included in the package',
  'Guardamos apenas a marca e os últimos 4 dígitos. O número completo fica no Stripe, nunca no Bora.':
      'We only store the brand and the last 4 digits. The full number stays with Stripe, never with Bora.',
  'Guardar':
      'Save',
  'Guardar como Casa?':
      'Save as Home?',
  'Guardar nova palavra-passe':
      'Save new password',
  'Histórico':
      'History',
  'Histórico de pedidos':
      'Order history',
  'Histórico recente':
      'Recent history',
  'Hoje':
      'Today',
  'Hoje, esta semana e o acerto de cada semana':
      'Today, this week and each week\'s settlement',
  'Hora':
      'Time',
  'Hora (opcional)':
      'Time (optional)',
  'INDISPONÍVEL':
      'UNAVAILABLE',
  'Ida + volta com desconto. Poupas €{0} face a duas corridas separadas.':
      'Round trip with a discount. You save €{0} compared to two separate rides.',
  'Ida + volta por €{0}':
      'Round trip for €{0}',
  'Inclui {0} € de taxa base (até 4 km)':
      'Includes €{0} base fee (up to 4 km)',
  'Incluída no plano':
      'Included in the plan',
  'Incluída no teu plano · {0}.ª de {1} hoje':
      'Included in your plan · {0} of {1} today',
  'Incluída no teu plano — não pagas nada ao motorista.':
      'Included in your plan — you pay the driver nothing.',
  'Indica um motivo (mínimo 3 caracteres)':
      'Give a reason (minimum 3 characters)',
  'Indica um número com 9 dígitos.':
      'Enter a 9-digit number.',
  'Indica um valor válido.':
      'Enter a valid amount.',
  'Indique o email da sua conta Bora. Enviamos-lhe uma ligação para definir uma palavra-passe nova.':
      'Enter the email of your Bora account. We will send you a link to set a new password.',
  'Indique o seu email.':
      'Enter your email.',
  'Indisponível':
      'Unavailable',
  'Indisponível temporariamente. Tenta daqui a pouco.':
      'Temporarily unavailable. Try again shortly.',
  'Informações sobre as taxas ':
      'Information about the fees ',
  'Informe a nova palavra-passe.':
      'Enter the new password.',
  'Indique a palavra-passe.':
      'Enter the password.',
  'Informe o seu email.':
      'Enter your email.',
  'Informe o seu nome.':
      'Enter your name.',
  'Informe o seu telemóvel.':
      'Enter your mobile number.',
  'Iniciar sessão':
      'Sign in',
  'Instagram':
      'Instagram',
  'Introduz o código abaixo para receber Bora Tokens na tua conta.':
      'Enter the code below to get Bora Tokens in your account.',
  'Introduz um código.':
      'Enter a code.',
  'Introduz um número de telemóvel português válido (9 dígitos).':
      'Enter a valid Portuguese mobile number (9 digits).',
  'Ir buscar':
      'Pick up',
  'Ir buscar (takeaway, sem entrega)':
      'Pick up (takeaway, no delivery)',
  'Janela horária (opcional)':
      'Time window (optional)',
  'Junta-te ao Bora App e ganhamos os dois €5!\n\nUsa o meu código: {0}\n\nFaz o teu primeiro pedido na app Bora — entrega em Guarda.':
      'Join Bora App and we both get €5!\n\nUse my code: {0}\n\nPlace your first order in the Bora app — delivery in Guarda.',
  'Juntar':
      'Join',
  'JÁ PAGO NA APP — não cobrar':
      'ALREADY PAID IN THE APP — do not charge',
  'Já atingiste o máximo de {0} paradas.':
      'You have reached the maximum of {0} stops.',
  'Já avaliaste esta limpeza.':
      'You have already rated this cleaning.',
  'Já não podes reagendar esta marcação.':
      'You can no longer reschedule this appointment.',
  'Já passaram mais de {0} min. Cancelar agora tem um custo:':
      'More than {0} min have passed. Cancelling now has a cost:',
  'Já pode entrar na sua conta Bora com a palavra-passe nova.':
      'You can now sign in to your Bora account with the new password.',
  'Já tenho conta?':
      'Already have an account?',
  'Já tens uma corrida em curso.':
      'You already have a ride in progress.',
  'Já tinhas usado este código — conta criada à mesma.':
      'You had already used this code — account created anyway.',
  'Já usaste as corridas de hoje — esta fica €{0} (preço de membro).':
      'You have used today\'s rides — this one costs €{0} (member price).',
  'Já usaste este código.':
      'You have already used this code.',
  'Já és estafeta. Liga ou desliga "{0}" na caixa "O que queres aceitar?" do teu ecrã de trabalho.':
      'You are already a courier. Turn "{0}" on or off in the "What do you want to accept?" box on your work screen.',
  'Km extra':
      'Extra km',
  'Lavagem Auto':
      'Car Wash',
  'Lavagens anteriores':
      'Previous washes',
  'Leva ~{0} € em dinheiro para a compra. O estafeta confirma o valor exato no talão.':
      'Bring ~€{0} in cash for the purchase. The courier confirms the exact amount on the receipt.',
  'Levar Compras':
      'Carry Groceries',
  'Ligar':
      'Call',
  'Ligação inválida':
      'Invalid link',
  'Limite de mensagens atingido. Podes contactar via WhatsApp ou Email.':
      'Message limit reached. You can get in touch via WhatsApp or Email.',
  'Limite dinheiro €40 excedido. Tens €{0} de dívida + €{1} deste pedido = €{2}. Escolhe Cartão ou MBWay.':
      '€40 cash limit exceeded. You have €{0} of debt + €{1} from this order = €{2}. Choose Card or MBWay.',
  'Limites: 30 msg/dia · 30 msg/sessão':
      'Limits: 30 msg/day · 30 msg/session',
  'Limpar hora':
      'Clear time',
  'Limpar janela':
      'Clear window',
  'Limpeza cancelada.':
      'Cleaning cancelled.',
  'Limpeza da casa':
      'Home cleaning',
  'Limpeza · {0}':
      'Cleaning · {0}',
  'Limpeza — {0}':
      'Cleaning — {0}',
  'Liquidação automática da dívida em carteira.':
      'Automatic settlement of the wallet debt.',
  'Lista de espera em {0}':
      'Waiting list at {0}',
  'Local da loja':
      'Store location',
  'Local do favor':
      'Errand location',
  'Localização':
      'Location',
  'Localização actual':
      'Current location',
  'Localização indisponível':
      'Location unavailable',
  'Login com biometria':
      'Biometric sign-in',
  'Login com biometria ativado.':
      'Biometric sign-in turned on.',
  'Loja':
      'Store',
  'Loja Bora':
      'Bora Store',
  'Lojas':
      'Stores',
  'Lojas e Farmácias':
      'Stores and Pharmacies',
  'MB WAY':
      'MB WAY',
  'MBWay':
      'MBWay',
  'Mais barato':
      'Cheapest',
  'Mais vendido':
      'Best seller',
  'Mais vendidos':
      'Best sellers',
  'Manter':
      'Keep',
  'Manter reserva':
      'Keep booking',
  'Marca e modelo (opcional)':
      'Make and model (optional)',
  'Marcar':
      'Book',
  'Marcar para depois':
      'Book for later',
  'Marcar todas':
      'Mark all',
  'Marcação cancelada. Reembolso a caminho.':
      'Appointment cancelled. Refund on the way.',
  'Marcação confirmada':
      'Appointment confirmed',
  'Marcação confirmada!':
      'Appointment confirmed!',
  'Marcação reagendada para {0} às {1}. Não há nada a pagar — o valor já está reservado.{2}':
      'Appointment rescheduled to {0} at {1}. There is nothing to pay — the amount is already reserved.{2}',
  'Matrícula':
      'Number plate',
  'Matrícula + cor (ex: AA-12-BB cinza)':
      'Number plate + colour (e.g.: AA-12-BB grey)',
  'Mensagem':
      'Message',
  'Mensagem copiada — cola no WhatsApp/SMS!':
      'Message copied — paste it into WhatsApp/SMS!',
  'Mensagem obrigatória':
      'Message required',
  'Menu indisponível':
      'Menu unavailable',
  'Mesa pronta!':
      'Table ready!',
  'Mesa silenciosa, cadeira bebé...':
      'Quiet table, high chair...',
  'Mesa vagou!':
      'A table has freed up!',
  'Meus Cartões':
      'My Cards',
  'Minhas Listas':
      'My Lists',
  'Minhas Reservas':
      'My Bookings',
  'Morada (opcional)':
      'Address (optional)',
  'Morada da limpeza':
      'Cleaning address',
  'Morada da parada':
      'Stop address',
  'Morada da paragem definida':
      'Stop address set',
  'Morada da paragem em casa':
      'Address of the stop at home',
  'Morada onde vamos buscar':
      'Address where we pick up',
  'Mostra este código ao estafeta na entrega':
      'Show this code to the courier on delivery',
  'Mostrar estafeta no mapa e calcular rotas em tempo real.':
      'Show the courier on the map and calculate routes in real time.',
  'Mostre ao estafeta na entrega':
      'Show it to the courier on delivery',
  'Motivo (obrigatório)':
      'Reason (required)',
  'Motivo do cancelamento':
      'Cancellation reason',
  'Motivo:':
      'Reason:',
  'Motorista':
      'Driver',
  'Motorista a caminho':
      'Driver on the way',
  'Motorista a caminho · chega em ~{0} min':
      'Driver on the way · arrives in ~{0} min',
  'Movimentos relacionados com este pedido.':
      'Transactions related to this order.',
  'Movimentos, comissões e pagamentos':
      'Transactions, commissions and payments',
  'Mudar dia':
      'Change day',
  'Mudar modo':
      'Switch mode',
  'Máximo de {0} paradas atingido.':
      'Maximum of {0} stops reached.',
  'Método':
      'Method',
  'Mínimo 6 caracteres.':
      'Minimum 6 characters.',
  'Na carteira, imediato (80% saldo + 20% pontos)':
      'In the wallet, immediately (80% balance + 20% points)',
  'Nenhum restaurante disponível':
      'No restaurants available',
  'Nenhuma':
      'None',
  'Nenhuma loja disponível nesta categoria.':
      'No stores available in this category.',
  'Nenhuma loja disponível no momento.':
      'No stores available right now.',
  'Nenhuma marcação cancelada':
      'No cancelled appointments',
  'Nenhuma profissional livre neste horário — podes reservar na mesma e nós encontramos a primeira disponível.':
      'No professional is free at this time — you can still book and we will find the first one available.',
  'Nenhuma reserva cancelada':
      'No cancelled bookings',
  'No ecrã de pedir motorista tens "Marcar para depois".':
      'On the request-a-driver screen you have "Book for later".',
  'Nome':
      'Name',
  'Nome completo':
      'Full name',
  'Nota para o motorista (opcional)':
      'Note for the driver (optional)',
  'Notas':
      'Notes',
  'Notas (opcional)':
      'Notes (optional)',
  'Notas para a profissional (opcional)':
      'Notes for the professional (optional)',
  'Notas: {0}':
      'Notes: {0}',
  'Notificação para {0}':
      'Notification for {0}',
  'Notificações':
      'Notifications',
  'Nova palavra-passe':
      'New password',
  'Não':
      'No',
  'Não compareceu':
      'Did not show up',
  'Não consegui localizar a loja ou a entrega. Escolhe uma sugestão da lista.':
      'I could not locate the store or the delivery. Choose a suggestion from the list.',
  'Não consegui localizar essa morada no mapa. Tenta acrescentar a rua e a cidade (ex.: Guarda).':
      'I could not locate that address on the map. Try adding the street and the city (e.g.: Guarda).',
  'Não consegui localizar essa morada no mapa. Tenta acrescentar a rua e a cidade.':
      'I could not locate that address on the map. Try adding the street and the city.',
  'Não consegui localizar {0}. Escolhe uma sugestão da lista.':
      'I could not locate {0}. Choose a suggestion from the list.',
  'Não consegui obter a tua localização. Ativa o GPS ou escreve a morada.':
      'I could not get your location. Turn on GPS or type the address.',
  'Não conseguimos apanhar a localização. Escreva a morada aqui em baixo — funciona na mesma.':
      'We could not get your location. Type the address below — it works just the same.',
  'Não conseguimos confirmar o pagamento agora. Vê o estado no ecrã da corrida.':
      'We cannot confirm the payment right now. Check the status on the ride screen.',
  'Não conseguimos enviar o email neste momento. Tente mais tarde ou fale connosco pelo apoio ao cliente.':
      'We cannot send the email at the moment. Try later or get in touch through customer support.',
  'Não disponível':
      'Not available',
  'Não disponível — {0} creditados ao saldo':
      'Not available — {0} credited to your balance',
  'Não editável após pagamento confirmado':
      'Not editable once payment is confirmed',
  'Não encontrei essa morada.':
      'I could not find that address.',
  'Não encontrei uma resposta automática para isso. 😔\n\nContacta-nos diretamente:\n📧 suporte@boraguarda.com\n📞 +351 937 501 673':
      'I could not find an automatic answer for that. 😔\n\nContact us directly:\n📧 suporte@boraguarda.com\n📞 +351 937 501 673',
  'Não encontrámos esta loja.':
      'We could not find this store.',
  'Não encontrámos este serviço.':
      'We could not find this service.',
  'Não encontrámos motorista para esta hora. O reembolso é automático — não precisas de fazer nada.':
      'We could not find a driver for this time. The refund is automatic — you do not need to do anything.',
  'Não encontrámos motorista para esta hora. Podes marcar outra viagem.':
      'We could not find a driver for this time. You can book another trip.',
  'Não foi possível abrir esta página.':
      'This page could not be opened.',
  'Não foi possível abrir o mapa.':
      'The map could not be opened.',
  'Não foi possível abrir o reagendamento.':
      'Rescheduling could not be opened.',
  'Não foi possível abrir os mapas neste telemóvel.':
      'Maps could not be opened on this phone.',
  'Não foi possível adicionar a parada.':
      'The stop could not be added.',
  'Não foi possível alterar a palavra-passe. Tente novamente.':
      'The password could not be changed. Please try again.',
  'Não foi possível apagar a conta. Tenta novamente mais tarde.':
      'The account could not be deleted. Try again later.',
  'Não foi possível ativar o login com biometria.':
      'Biometric sign-in could not be turned on.',
  'Não foi possível cancelar.':
      'It could not be cancelled.',
  'Não foi possível cancelar. Tenta de novo.':
      'It could not be cancelled. Try again.',
  'Não foi possível carregar o saldo. Tenta de novo.':
      'The balance could not be loaded. Try again.',
  'Não foi possível chamar a volta.':
      'The return trip could not be called.',
  'Não foi possível concluir o pedido. Verifique a ligação à internet e tente novamente.':
      'The order could not be completed. Check your internet connection and try again.',
  'Não foi possível confirmar.':
      'It could not be confirmed.',
  'Não foi possível criar a reserva. Tenta de novo.':
      'The booking could not be created. Try again.',
  'Não foi possível criar o pedido. Tente novamente.':
      'The order could not be created. Please try again.',
  'Não foi possível criar o pedido. Tente outra vez.':
      'The order could not be created. Please try again.',
  'Não foi possível entrar nesse perfil. Tenta novamente.':
      'You could not switch to that profile. Try again.',
  'Não foi possível enviar a avaliação.':
      'The rating could not be sent.',
  'Não foi possível enviar a mensagem.':
      'The message could not be sent.',
  'Não foi possível enviar a substituição.':
      'The replacement could not be sent.',
  'Não foi possível enviar. Tenta de novo.':
      'It could not be sent. Try again.',
  'Não foi possível enviar. Tente outra vez.':
      'It could not be sent. Please try again.',
  'Não foi possível garantir a volta. A corrida não foi pedida — tenta outra vez.':
      'The return trip could not be secured. The ride was not requested — try again.',
  'Não foi possível guardar a morada agora — podes adicionar depois.':
      'The address could not be saved right now — you can add it later.',
  'Não foi possível iniciar a chamada.':
      'The call could not be started.',
  'Não foi possível iniciar o MB WAY. Confirma o número e tenta de novo.':
      'MB WAY could not be started. Check the number and try again.',
  'Não foi possível iniciar o MB Way. Confirma o número e tenta de novo.':
      'MB Way could not be started. Check the number and try again.',
  'Não foi possível iniciar o MBWay. Confirma o número e tenta de novo.':
      'MBWay could not be started. Check the number and try again.',
  'Não foi possível iniciar o pagamento da volta.':
      'The payment for the return trip could not be started.',
  'Não foi possível iniciar o pagamento.':
      'The payment could not be started.',
  'Não foi possível iniciar o pagamento. Tenta de novo.':
      'The payment could not be started. Try again.',
  'Não foi possível iniciar o pagamento. Tente novamente.':
      'The payment could not be started. Please try again.',
  'Não foi possível ligar.':
      'The call could not be made.',
  'Não foi possível parar a série.':
      'The series could not be stopped.',
  'Não foi possível pedir a corrida.':
      'The ride could not be requested.',
  'Não foi possível remover a parada.':
      'The stop could not be removed.',
  'Não foi possível resgatar o código.':
      'The code could not be redeemed.',
  'Não foi possível resgatar: {0}':
      'Could not redeem: {0}',
  'Não foi possível responder: {0}':
      'Could not reply: {0}',
  'Não foi possível trocar de perfil. Tenta novamente.':
      'The profile could not be switched. Try again.',
  'Não foi possível usar o código — conta criada à mesma.':
      'The code could not be used — account created anyway.',
  'Não há nada a pagar — o valor que já pagaste fica reservado para esta marcação.':
      'There is nothing to pay — the amount you already paid stays reserved for this appointment.',
  'Não pode fazer pedidos · regularize':
      'You cannot place orders · settle up',
  'Não recebemos a confirmação MB WAY. Se pagaste, reabre o pedido; senão tenta de novo.':
      'We did not receive the MB WAY confirmation. If you paid, reopen the order; otherwise try again.',
  'Não recebemos a confirmação MB Way. Se pagaste, reabre a reserva; senão tenta de novo.':
      'We did not receive the MB Way confirmation. If you paid, reopen the booking; otherwise try again.',
  'Não recebemos a confirmação MBWay. A corrida foi cancelada e não foste cobrado.':
      'We did not receive the MBWay confirmation. The ride was cancelled and you were not charged.',
  'Não recebemos a confirmação MBWay. A corrida não foi pedida e não foste cobrado.':
      'We did not receive the MBWay confirmation. The ride was not requested and you were not charged.',
  'Não recebemos a confirmação MBWay. Se pagaste, reabre os Planos; senão tenta de novo.':
      'We did not receive the MBWay confirmation. If you paid, reopen Plans; otherwise try again.',
  'Não recebemos a confirmação do pagamento. A parada não foi adicionada.':
      'We did not receive the payment confirmation. The stop was not added.',
  'Não recebeu? Confirme a pasta de spam antes de pedir outra vez.':
      'Did not receive it? Check your spam folder before requesting again.',
  'Não reembolsado':
      'Not refunded',
  'Não vais receber notificação se vagar.':
      'You will not be notified if one frees up.',
  'Número MB WAY':
      'MB WAY number',
  'Número MB Way':
      'MB Way number',
  'Número MBWay':
      'MBWay number',
  'Número MBWay inválido (9 dígitos).':
      'Invalid MBWay number (9 digits).',
  'O carrinho está vazio.':
      'The cart is empty.',
  'O carro':
      'The car',
  'O carro está lavado e a caminho de volta.':
      'The car has been washed and is on its way back.',
  'O carro foi entregue. Confirme para fechar.':
      'The car has been delivered. Confirm to close.',
  'O carro já está com o lavador.':
      'The car is already with the washer.',
  'O carro já está no ponto de recolha.':
      'The car is already at the pickup point.',
  'O cartão {0} •••• {1} deixa de estar guardado. Podes voltar a guardá-lo no próximo pagamento.':
      'Card {0} •••• {1} will no longer be saved. You can save it again on your next payment.',
  'O desconto em Bora Tokens excede o máximo de {0}% do pedido.':
      'The Bora Tokens discount exceeds the maximum of {0}% of the order.',
  'O estafeta precisa de ~€{0} (orçaste €{1}). Pagas o valor do talão.':
      'The courier needs ~€{0} (you budgeted €{1}). You pay the amount on the receipt.',
  'O estafeta vê a foto antes de aceitar. Evita surpresas de tamanho/peso.':
      'The courier sees the photo before accepting. It avoids surprises in size/weight.',
  'O meu trabalho no Bora':
      'My work at Bora',
  'O motorista chega em ~{0} min':
      'Your driver arrives in ~{0} min',
  'O motorista chegou':
      'The driver has arrived',
  'O pagamento do plano está disponível na app móvel.':
      'Plan payment is available in the mobile app.',
  'O pagamento foi feito, mas a ativação falhou. Reabre os Planos para confirmar, ou contacta o suporte.':
      'The payment went through, but activation failed. Reopen Plans to confirm, or contact support.',
  'O pagamento não foi concluído — ainda não começámos a procurar motorista e não foste cobrado. Toca em «Pagar de novo» ou cancela sem custo.':
      'The payment was not completed — we have not started looking for a driver and you were not charged. Tap "Pay again" or cancel at no cost.',
  'O pagamento por cartão está disponível na app móvel.':
      'Card payment is available in the mobile app.',
  'O parceiro leva o pedido até à viatura':
      'The partner brings the order to the car',
  'O parceiro vai marcar pronto a qualquer momento':
      'The partner will mark it ready at any moment',
  'O pedido já estava cancelado.':
      'The order had already been cancelled.',
  'O preço mudou entretanto. Volte atrás e peça de novo.':
      'The price has changed in the meantime. Go back and order again.',
  'O que compraste':
      'What you bought',
  'O que precisas hoje?':
      'What do you need today?',
  'O que precisas?':
      'What do you need?',
  'O que queres pedir hoje?':
      'What do you want to order today?',
  'O restaurante chama-te quando houver mesa.':
      'The restaurant will call you when a table is free.',
  'O seu código de entrega':
      'Your delivery code',
  'O seu telemóvel':
      'Your mobile number',
  'O teu código':
      'Your code',
  'O teu estafeta':
      'Your courier',
  'O teu motorista':
      'Your driver',
  'O valor da compra ajusta-se ao talão real.':
      'The purchase amount is adjusted to the actual receipt.',
  'Obrigado pela avaliação! 💚':
      'Thank you for your review! 💚',
  'Obrigado pela tua avaliação!':
      'Thank you for your review!',
  'Obrigatório':
      'Required',
  'Ocasião':
      'Occasion',
  'Olá Bora! Preciso de ajuda.':
      'Hi Bora! I need help.',
  'Olá! Sou a Bora IA. Como posso ajudar?':
      'Hi! I am Bora AI. How can I help?',
  'Olá! 👋 Sou o assistente de suporte Bora. Como posso ajudar?\n\nEscolhe uma pergunta frequente abaixo ou escreve a tua dúvida.':
      'Hi! 👋 I am the Bora support assistant. How can I help?\n\nPick a frequent question below or write your own.',
  'Onde':
      'Where',
  'Onde entregar':
      'Where to deliver',
  'Onde está e com quem fica a chave':
      'Where the key is and who keeps it',
  'Onde está o carro':
      'Where the car is',
  'Onde é o favor?':
      'Where is the errand?',
  'Opcional':
      'Optional',
  'Opções do cartão':
      'Card options',
  'Ordenar:':
      'Sort:',
  'Original':
      'Original',
  'Orçado':
      'Budgeted',
  'Os dias riscados não cumprem o aviso prévio de {0} dia. Se precisares para mais cedo, fala com a loja — o contacto está na página.':
      'The crossed-out days do not meet the {0}-day notice. If you need it sooner, talk to the store — the contact is on the page.',
  'Os meus endereços':
      'My addresses',
  'Os meus ganhos':
      'My earnings',
  'Os pagamentos no cartão estão desativados de momento.':
      'Card payments are currently disabled.',
  'Os seus contactos':
      'Your contact details',
  'Os teus dados pessoais serão apagados imediatamente.\n\nPor obrigação legal, os dados fiscais (faturas) são guardados por 10 anos.\n\nConfirmar?':
      'Your personal data will be deleted immediately.\n\nBy legal obligation, tax data (invoices) is kept for 10 years.\n\nConfirm?',
  'Os teus pedidos anteriores nesta loja vão aparecer aqui para reordenar com um toque.':
      'Your previous orders at this store will appear here so you can reorder in one tap.',
  'Os tokens são creditados na tua carteira Bora e podem ser usados como desconto até 50% no checkout.':
      'Tokens are credited to your Bora wallet and can be used as a discount of up to 50% at checkout.',
  'Outro':
      'Other',
  'Outro valor (€)':
      'Other amount (€)',
  'Paga agora o valor total do serviço: {0}.\nNão há mais nada a pagar na loja.':
      'Pay the full service amount now: {0}.\nThere is nothing else to pay at the store.',
  'Paga ao lavador na entrega':
      'Pay the washer on delivery',
  'Pagamento':
      'Payment',
  'Pagamento MBWay não confirmado ou expirou.':
      'MBWay payment not confirmed or expired.',
  'Pagamento cancelado ou recusado.':
      'Payment cancelled or declined.',
  'Não foi possível pedir a corrida. Não foste cobrado.':
      "We couldn't request the ride. You were not charged.",
  'Pagamento cancelado. A corrida não foi pedida e não foste cobrado.':
      "Payment cancelled. The ride was not requested and you were not charged.",
  'A confirmar o pagamento… Se foi aprovado, a corrida segue sozinha dentro de momentos.':
      "Confirming the payment… If it was approved, your ride will go ahead by itself in a moment.",
  'Pagaste a ida e volta, mas a ida não chegou a ser pedida':
      "You paid for the round trip, but the outbound ride was never requested",
  'O teu pagamento está guardado e a Bora já foi avisada — vamos falar contigo. Não precisas de pagar outra vez.':
      "Your payment is safe and Bora has been notified — we'll get in touch. You don't need to pay again.",
  'Já fiz a ida — chamar a volta':
      "I already took the outbound ride — call the return",
  'Pagamento cancelado.':
      'Payment cancelled.',
  'Pagamento cancelado. A corrida não foi pedida.':
      'Payment cancelled. The ride was not requested.',
  'Pagamento cancelado. A reserva não ficou marcada.':
      'Payment cancelled. The booking was not made.',
  'Pagamento cancelado. Não foi cobrado nada.':
      'Payment cancelled. Nothing was charged.',
  'Pagamento cancelado. Sem cobrança.':
      'Payment cancelled. No charge.',
  'Pagamento com cartão guardado não foi concluído. Tenta de novo ou usa um cartão diferente.':
      'The payment with the saved card was not completed. Try again or use a different card.',
  'Pagamento com cartão guardado não foi concluído. Tenta de novo.':
      'The payment with the saved card was not completed. Try again.',
  'Pagamento confirmado mas a criação do pedido demorou. Verifica o histórico em alguns segundos.':
      'Payment confirmed but creating the order took a while. Check your history in a few seconds.',
  'Pagamento confirmado. A criar pedido...':
      'Payment confirmed. Creating order...',
  'Pagamento confirmado. 💚':
      'Payment confirmed. 💚',
  'Pagamento da marcação':
      'Appointment payment',
  'Pagamento devolvido — não foi possível adicionar a parada. {0}':
      'Payment refunded — the stop could not be added. {0}',
  'Pagamento em dinheiro: não há reembolso a fazer.\n\nA tua conta ficará com uma dívida de {0} € (taxa de cancelamento). O valor será descontado automaticamente na tua próxima compra.':
      'Cash payment: there is no refund to make.\n\nYour account will carry a debt of €{0} (cancellation fee). The amount will be deducted automatically on your next purchase.',
  'Pagamento em dinheiro: não há reembolso a fazer.\n\nCancelamento gratuito — ainda nenhum estafeta aceitou o teu pedido.':
      'Cash payment: there is no refund to make.\n\nFree cancellation — no courier has accepted your order yet.',
  'Pagamento em validação — confirma no ecrã do pedido.':
      'Payment being validated — check on the order screen.',
  'Pagamento em validação — verifica no ecrã da reserva.':
      'Payment being validated — check on the booking screen.',
  'Pagamento não concluído':
      'Payment not completed',
  'Pagamento não concluído.':
      'Payment not completed.',
  'Pagamento não concluído. A corrida não foi pedida.':
      'Payment not completed. The ride was not requested.',
  'Pagamento não pôde ser concluído.':
      'The payment could not be completed.',
  'Pagamento pendente — conclui para garantires a tua limpeza.':
      'Payment pending — complete it to secure your cleaning.',
  'Pagamento por cartão ainda não está disponível.':
      'Card payment is not available yet.',
  'Pagamento por cartão indisponível. Tente MBWay ou dinheiro.\n({0})':
      'Card payment unavailable. Try MBWay or cash.\n({0})',
  'Pagamento seguro':
      'Secure payment',
  'Pagamentos por cartão disponíveis apenas em dispositivos móveis.':
      'Card payments are available on mobile devices only.',
  'Pagar':
      'Pay',
  'Pagar agora':
      'Pay now',
  'Pagar com saldo Bora':
      'Pay with Bora balance',
  'Pagar de novo':
      'Pay again',
  'Pagar dívida':
      'Pay debt',
  'Pagar dívida (€{0})':
      'Pay debt (€{0})',
  'Pagar dívida agora ({0} €)':
      'Pay debt now (€{0})',
  'Pagar mais (excedente vira saldo)':
      'Pay more (the surplus becomes balance)',
  'Pagar {0} e adicionar':
      'Pay {0} and add',
  'Pagar {0} €':
      'Pay {0} €',
  'Pagar €3 e reservar':
      'Pay €3 and book',
  'Pagar €{0}':
      'Pay €{0}',
  'Pagaste €{0}{1}':
      'You paid €{0}{1}',
  'Pago pela app':
      'Paid in the app',
  'Pago, mas falhou ativar a ida e volta. Fala com o suporte — ninguém foi chamado.':
      'Paid, but activating the round trip failed. Contact support — nobody was called.',
  'Pago, mas falhou criar a corrida. Fala com o suporte.':
      'Paid, but creating the ride failed. Contact support.',
  'Pago: {0} € — valor total do serviço. Não há mais nada a pagar na loja.':
      'Paid: €{0} — full service amount. There is nothing else to pay at the store.',
  'Pague com cartão de crédito ou débito.':
      'Pay by credit or debit card.',
  'Pague diretamente ao parceiro ao levantar.':
      'Pay the partner directly when you pick it up.',
  'Painel Admin':
      'Admin Panel',
  'Painel do estafeta':
      'Courier panel',
  'Palavra-passe':
      'Password',
  'Palavra-passe alterada':
      'Password changed',
  'Para a compra, o cartão pode segurar ~{0} € como garantia (estimativa ×1,2). Pagas só o valor do talão — o resto é libertado.':
      'For the purchase, the card may hold ~€{0} as a guarantee (estimate ×1,2). You only pay the amount on the receipt — the rest is released.',
  'Para grupos com mais de 12 pessoas, contacta o restaurante directamente para garantir disponibilidade.':
      'For groups of more than 12 people, contact the restaurant directly to check availability.',
  'Para grupos com mais de 12 pessoas, contacta o restaurante directamente.':
      'For groups of more than 12 people, contact the restaurant directly.',
  'Para onde vais?':
      'Where are you going?',
  'Para te candidatares, entra com a tua conta Bora ou cria uma. Se já és cliente, é a mesma conta — não repetes os dados.':
      'To apply, sign in with your Bora account or create one. If you are already a customer, it is the same account — you do not repeat your details.',
  'Parada adicionada.':
      'Stop added.',
  'Parada extra — {0}':
      'Extra stop — {0}',
  'Parada {0}':
      'Stop {0}',
  'Paradas':
      'Stops',
  'Paradas ({0} × €{1})':
      'Stops ({0} × €{1})',
  'Paragem em casa':
      'Stop at home',
  'Paragem em tua casa (obrigatória)':
      'Stop at your place (required)',
  'Parar a recorrência?':
      'Stop the recurrence?',
  'Parar recorrência ({0})':
      'Stop recurrence ({0})',
  'Parar série':
      'Stop series',
  'Partilha o teu código com amigos.':
      'Share your code with friends.',
  'Partilhar':
      'Share',
  'Passa por outro sítio a caminho — €{0} por parada. A parada não está incluída no plano.{1}':
      'Stop somewhere else on the way — €{0} per stop. The stop is not included in the plan.{1}',
  'Passadas':
      'Past',
  'Pede a corrida outra vez para escolheres o pagamento — a anterior não chegou a ter motorista e não foi cobrada.':
      'Request the ride again to choose the payment — the previous one never got a driver and was not charged.',
  'Pedido cancelado. Sem qualquer custo.':
      'Order cancelled. At no cost.',
  'Pedido cancelado. Taxa de {0} € descontada na próxima compra.':
      'Order cancelled. €{0} fee deducted on your next purchase.',
  'Pedido cancelado. Taxa: {0} €.':
      'Order cancelled. Fee: €{0}.',
  'Pedido criado. A aguardar confirmação de pagamento.':
      'Order created. Awaiting payment confirmation.',
  'Pedido de adesão enviado. A equipa Bora vai ativar o teu plano em breve.':
      'Join request sent. The Bora team will activate your plan shortly.',
  'Pedido fechado. Obrigado!':
      'Order closed. Thank you!',
  'Pedido {0}':
      'Order {0}',
  'Pedidos':
      'Orders',
  'Pedidos especiais':
      'Special requests',
  'Pedir comida, compras e serviços':
      'Order food, shopping and services',
  'Pedir de novo':
      'Reorder',
  'Ver a foto que enviaste':
      'See the photo you sent',
  'Mudar de modo':
      'Switch mode',
  'Lavagem de carros':
      'Car wash',
  'Pedir lavagem':
      'Request a wash',
  'Pedir nova ligação':
      'Request a new link',
  'Pedir um favor':
      'Ask for an errand',
  'Pendente':
      'Pending',
  'Perfil':
      'Profile',
  'Perguntas frequentes':
      'Frequently asked questions',
  'Permissões de pedidos':
      'Order permissions',
  'Pesquisar endereço':
      'Search address',
  'Pesquisar endereço de entrega':
      'Search delivery address',
  'Pesquisar endereço de recolha':
      'Search pickup address',
  'Pesquisar loja ou supermercado':
      'Search store or supermarket',
  'Pesquisar loja...':
      'Search store...',
  'Pesquisar restaurantes':
      'Search restaurants',
  'Pessoas':
      'People',
  'Plano':
      'Plan',
  'Plano Mensal':
      'Monthly Plan',
  'Plano Quinzenal':
      'Fortnightly Plan',
  'Plano Semanal':
      'Weekly Plan',
  'Plano ativo! Já podes usar as corridas incluídas.':
      'Plan active! You can now use the included rides.',
  'Planos':
      'Plans',
  'Planos Bora Motorista':
      'Bora Driver Plans',
  'Planos disponíveis':
      'Available plans',
  'Pode ter mudado de morada ou já não estar disponível.':
      'It may have moved or may no longer be available.',
  'Podes escrever a morada completa à mão.':
      'You can type the full address by hand.',
  'Podes sair da fila a qualquer momento.':
      'You can leave the queue at any time.',
  'Política de Privacidade':
      'Privacy Policy',
  'Ponto de recolha':
      'Pickup point',
  'Por hora':
      'Per hour',
  'Por tamanho':
      'By size',
  'Precisa de iniciar sessão para pedir.':
      'You need to sign in to order.',
  'Precisamos do seu nome e telemóvel para lhe ligarmos se algo correr mal com o seu pedido. Não é usado para mais nada.':
      'We need your name and mobile number so we can call you if anything goes '
          'wrong with your order. It is not used for anything else.',
  'Precisas de conta Bora':
      'You need a Bora account',
  'Predefinido':
      'Default',
  'Preencha os endereços da loja e de entrega.':
      'Fill in the store and delivery addresses.',
  'Preencha os endereços de recolha e entrega.':
      'Fill in the pickup and delivery addresses.',
  'Preenche a morada da limpeza.':
      'Fill in the cleaning address.',
  'Preenche rótulo e endereço.':
      'Fill in the label and address.',
  'Premium':
      'Premium',
  'Prepara-te para sair.':
      'Get ready to head out.',
  'Preço':
      'Price',
  'Preço (€)':
      'Price (€)',
  'Preço estimado: €{0}':
      'Estimated price: €{0}',
  'Preço total':
      'Total price',
  'Primeira disponível (recomendado)':
      'First available (recommended)',
  'Primeira vez como estafeta?':
      'First time as a courier?',
  'Principal':
      'Main',
  'Privacidade e Cookies':
      'Privacy and Cookies',
  'Procura uma mesa noutro restaurante.':
      'Look for a table at another restaurant.',
  'Procurar disponibilidade':
      'Search availability',
  'Procurar em {0}...':
      'Search in {0}...',
  'Procurar mesa':
      'Find a table',
  'Produto original':
      'Original product',
  'Produtos':
      'Products',
  'Produtos de limpeza':
      'Cleaning products',
  'Profissionais de limpeza verificadas, preço fechado à cabeça e pagamento só depois de confirmares o serviço.':
      'Verified cleaning professionals, a fixed price up front and payment only after you confirm the service.',
  'Profissional':
      'Professional',
  'Profunda':
      'Deep',
  'Promo':
      'Promo',
  'Promoção':
      'Promotion',
  'Pronto':
      'Ready',
  'Pronto em menos de 1 min':
      'Ready in under 1 min',
  'Pronto em ~{0} min':
      'Ready in ~{0} min',
  'Pronto para levantar':
      'Ready for pickup',
  'Pronto às {0}':
      'Ready at {0}',
  'Pronto às {0}:{1}':
      'Ready at {0}:{1}',
  'Propor substituição':
      'Suggest a replacement',
  'Próximas':
      'Upcoming',
  'Pós-obras':
      'After works',
  'Qualquer disponível':
      'Any available',
  'Qualquer hora':
      'Any time',
  'Quando':
      'When',
  'Quando fizerem o 1º pedido (≥€20) entregue, vocês recebem 1000 Bora Tokens cada (≈€5).':
      'When they place their 1st delivered order (≥€20), you each get 1000 Bora Tokens (≈€5).',
  'Quando pagares com cartão, guardamo-lo aqui para o pagamento seguinte ser só um toque.':
      'When you pay by card, we save it here so your next payment is just one tap.',
  'Quando precisas?':
      'When do you need it?',
  'Quando queres?':
      'When do you want it?',
  'Quantas horas? (mín. {0} h)':
      'How many hours? (min. {0} h)',
  'Quanto queres pagar?':
      'How much do you want to pay?',
  'Quase pronto…':
      'Almost ready…',
  'Quer juntar uma foto do carro?':
      'Would you like to add a photo of the car?',
  'Quer que a profissional leve os produtos de limpeza, ou prefere que ela use os seus (de casa)?':
      'Would you like the professional to bring the cleaning products, or do you prefer her to use yours (from home)?',
  'Queres entrar com a tua digital ou rosto da próxima vez? Podes ligar ou desligar isto no perfil quando quiseres.':
      'Do you want to sign in with your fingerprint or face next time? You can turn this on or off in your profile whenever you want.',
  'Quero aderir':
      'I want to join',
  'Reagendada':
      'Rescheduled',
  'Reagendada · era {0}':
      'Rescheduled · was {0}',
  'Reagendar':
      'Reschedule',
  'Reagendar marcação':
      'Reschedule',
  'Receba uma notificação e confirme no MBWay.':
      'You get a notification and confirm in MBWay.',
  'Recebe um pedido na app MB WAY':
      'You get a request in the MB WAY app',
  'Recebemos. Resposta até {0} h.':
      'We got it. Reply within {0}h.',
  'Receber pagamentos':
      'Receive payments',
  'Recebes €{0} desta corrida. A volta já está paga — não cobres nada ao cliente.':
      'You get €{0} from this ride. The return trip is already paid — do not charge the customer anything.',
  'Recebes €{0} desta corrida. O cliente já pagou os €{1} online — não cobres nada ao cliente.':
      'You get €{0} from this ride. The customer already paid €{1} online — do not charge the customer anything.',
  'Recebes €{0} desta corrida. Os €{1} que o cliente paga NÃO são teus — recolhes em mão por conta da Bora, que acerta contigo no fim da semana.':
      'You get €{0} from this ride. The €{1} the customer pays is NOT yours — you collect it in cash on Bora\'s behalf, and Bora settles up with you at the end of the week.',
  'Recebeste {0} tokens (≈€{1}) — já estão na tua conta.':
      'You received {0} tokens (≈€{1}) — they are already in your account.',
  'Recebeste {0} € de cashback no teu Saldo Bora!':
      'You received €{0} cashback in your Bora Balance!',
  'Receita médica':
      'Prescription',
  'Recolha':
      'Pickup',
  'Recolha e entrega incluídas. Sem taxas por cima.':
      'Pickup and delivery included. No fees on top.',
  'Recolha: ':
      'Pickup: ',
  'Recorrência':
      'Recurrence',
  'Recorrência cancelada.':
      'Recurrence cancelled.',
  'Recusada':
      'Declined',
  'Recusada (reembolso)':
      'Declined (refunded)',
  'Recusar':
      'Decline',
  'Reembolsado':
      'Refunded',
  'Reembolso 100% se cancelares até 2h antes.':
      '100% refund if you cancel up to 2h before.',
  'Registar':
      'Register',
  'Rejeitar':
      'Reject',
  'Rejeitar tudo':
      'Reject all',
  'Remover':
      'Remove',
  'Remover cartão':
      'Remove card',
  'Remover cartão?':
      'Remove card?',
  'Remover foto':
      'Remove photo',
  'Remover foto de perfil?':
      'Remove profile photo?',
  'Remover parada':
      'Remove stop',
  'Repetir?':
      'Repeat?',
  'Reserva cancelada.':
      'Booking cancelled.',
  'Reserva cancelada. O reembolso é feito automaticamente.':
      'Booking cancelled. The refund is made automatically.',
  'Reserva criada — falta concluir o pagamento no ecrã da reserva.':
      'Booking created — you still need to complete the payment on the booking screen.',
  'Reserva marcada e paga. Já estamos à procura de motorista.':
      'Booking made and paid. We are already looking for a driver.',
  'Reserva marcada.':
      'Booking made.',
  'Reserva marcada. Pagas em dinheiro ao motorista.':
      'Booking made. You pay the driver in cash.',
  'Reserva pendente! O parceiro confirma em breve.':
      'Booking pending! The partner will confirm shortly.',
  'Reserva submetida! O pagamento MB Way está a ser processado.':
      'Booking submitted! The MB Way payment is being processed.',
  'Reservar mesa':
      'Book a table',
  'Reservar — {0}':
      'Book — {0}',
  'Resgata tokens com um código promocional':
      'Redeem tokens with a promo code',
  'Resgatar':
      'Redeem',
  'Resgatar código':
      'Redeem code',
  'Resposta do parceiro:':
      'Partner\'s reply:',
  'Resposta até {0} h em {1}':
      'Reply within {0}h on {1}',
  'Resposta em até {0}h · {1}':
      'Reply within {0}h · {1}',
  'Resposta imediata · 24/7':
      'Instant reply · 24/7',
  'Restam {0} hoje · {1} nesta sessão':
      '{0} left today · {1} in this session',
  'Restaurante':
      'Restaurant',
  'Restaurante a preparar o pedido':
      'Restaurant preparing the order',
  'Restaurante a preparar — {0}':
      'Restaurant preparing — {0}',
  'Restaurante sem localização definida. Contacte o suporte.':
      'Restaurant with no location set. Contact support.',
  'Resumo':
      'Summary',
  'Resumo do pedido':
      'Order summary',
  'Rua e número':
      'Street and number',
  'Rua, número, cidade':
      'Street, number, city',
  'Rótulo':
      'Label',
  'SUBSTITUÍDO':
      'REPLACED',
  'Saco':
      'Bag',
  'Saco de transporte ({0})':
      'Carrier bag ({0})',
  'Saco para viagem':
      'Bag to go',
  'Sair':
      'Leave',
  'Sair da fila':
      'Leave the queue',
  'Sair da fila?':
      'Leave the queue?',
  'Saldo Bora':
      'Bora Balance',
  'Saldo Bora aplicado':
      'Bora Balance applied',
  'Saldo Bora — instantâneo':
      'Bora Balance — instant',
  'Saldo devedor anterior':
      'Previous outstanding balance',
  'Saldo devedor — descontado na próxima compra':
      'Outstanding balance — deducted on your next purchase',
  'Saldo livre + tokens + histórico':
      'Free balance + tokens + history',
  'Saldo livre nunca expira. Tokens dão até 50% desconto no checkout.':
      'Free balance never expires. Tokens give up to 50% off at checkout.',
  'Saldo não reembolsável em dinheiro.':
      'Balance is not refundable in cash.',
  'Salgados, doces e bolos por encomenda.':
      'Savouries, sweets and cakes to order.',
  'Saltar':
      'Skip',
  'Saltar por agora':
      'Skip for now',
  'Saíste da fila.':
      'You left the queue.',
  'Se este email estiver registado, enviámos-lhe uma ligação para definir uma palavra-passe nova. A ligação é válida durante 1 hora.':
      'If this email is registered, we have sent you a link to set a new password. The link is valid for 1 hour.',
  'Se não apareceres, €3 ficam para o restaurante.':
      'If you do not show up, €3 goes to the restaurant.',
  'Se quiser, junte uma foto de como o carro está agora. É rápido e fica tudo claro entre nós desde o início.':
      'If you like, add a photo of how the car looks now. It is quick and keeps everything clear between us from the start.',
  'Seguinte':
      'Next',
  'Segunda a Sexta · fim de semana não incluído':
      'Monday to Friday · weekend not included',
  'Seleccionar endereço':
      'Select address',
  'Selecione um endereço válido nas sugestões para obter coordenadas.':
      'Select a valid address from the suggestions to get coordinates.',
  'Sem avisos activos':
      'No active alerts',
  'Sem categorias disponíveis.':
      'No categories available.',
  'Sem corrida ativa.':
      'No active ride.',
  'Sem entradas na fila':
      'No entries in the queue',
  'Sem horários disponíveis neste dia.\nEscolhe outro dia.':
      'No times available on this day.\nChoose another day.',
  'Sem marcações anteriores':
      'No previous appointments',
  'Sem mensagens. Seja o primeiro a escrever!':
      'No messages. Be the first to write!',
  'Sem movimentos ainda.':
      'No transactions yet.',
  'Sem notificações.':
      'No notifications.',
  'Sem orçamento — verifica a ligação e tenta de novo.':
      'No quote — check your connection and try again.',
  'Sem pagamento':
      'No payment',
  'Sem pedido para acompanhar.':
      'No order to track.',
  'Sem pré-pagamento até confirmares.':
      'No prepayment until you confirm.',
  'Sem pré-pagamento — esta opção é gratuita.':
      'No prepayment — this option is free.',
  'Sem pré-pagamento. Esta opção é gratuita.':
      'No prepayment. This option is free.',
  'Sem reservas anteriores':
      'No previous bookings',
  'Sem resultados para "{0}"':
      'No results for "{0}"',
  'Sem resultados para essa pesquisa.':
      'No results for that search.',
  'Sem sugestões automáticas neste momento.':
      'No automatic suggestions right now.',
  'Sem taxa de entrega. Recebes aviso quando estiver pronto.':
      'No delivery fee. You get a notification when it is ready.',
  'Deixar à porta':
      'Leave at the door',
  'O estafeta deixa o pedido à tua porta e tira uma foto.':
      'The courier leaves the order at your door and takes a photo.',
  'Com pagamento em dinheiro o estafeta entrega-te o pedido em mão.':
      'With cash payment the courier hands you the order in person.',
  'Sem tokens disponíveis':
      'No tokens available',
  'Sentado':
      'Dine in',
  'Serviço':
      'Service',
  'Serviços':
      'Services',
  'Serás o próximo: o motorista está a terminar uma viagem perto de ti e segue logo para a tua recolha.':
      'You are next: the driver is finishing a trip near you and will head straight to your pickup.',
  'O teu motorista aceitou a tua corrida e está a terminar outra viagem aqui perto. Segue logo para a tua recolha — és o próximo.':
      'Your driver accepted your ride and is finishing another trip nearby. They will head to your pickup right after — you are next.',
  '{0} aceitou a tua corrida · está a terminar outra viagem · chega em ~{1} min':
      '{0} accepted your ride · finishing another trip · arriving in ~{1} min',
  'O teu motorista aceitou · está a terminar outra viagem · chega em ~{0} min':
      'Your driver accepted · finishing another trip · arriving in ~{0} min',
  '{0} aceitou a tua corrida · está a terminar outra viagem':
      '{0} accepted your ride · finishing another trip',
  'O teu motorista aceitou · está a terminar outra viagem':
      'Your driver accepted · finishing another trip',
  '{0} aceitou a tua corrida': '{0} accepted your ride',
  'Sessão biométrica expirada. Entra com a palavra-passe.':
      'Biometric session expired. Sign in with your password.',
  'Sessão expirou.':
      'Session expired.',
  'Sessão inválida após refresh. Faz logout e login novamente.':
      'Invalid session after refresh. Sign out and sign in again.',
  'Sessão terminada.':
      'Session ended.',
  'Sim — motos e carros elegíveis':
      'Yes — eligible motorbikes and cars',
  'Sim, desistir':
      'Yes, give up',
  'Sim, novo pedido':
      'Yes, new order',
  'Sistema em configuração. Contacta WhatsApp/Email.':
      'System being set up. Get in touch on WhatsApp/Email.',
  'Slots disponíveis ({0})':
      'Available slots ({0})',
  'Sobre':
      'About',
  'Sobre pedido #{0}':
      'About order #{0}',
  'Sobremesas':
      'Desserts',
  'Solicitar entrega':
      'Request delivery',
  'Soma dos itens':
      'Sum of items',
  'Sou Cliente':
      'I am a Customer',
  'Sou Estafeta':
      'I am a Courier',
  'Sou Parceiro':
      'I am a Partner',
  'Standard':
      'Standard',
  'Substituir produto?':
      'Replace product?',
  'Substituído{0} · {1}':
      'Replaced{0} · {1}',
  'Subtotal':
      'Subtotal',
  'Sugestão':
      'Suggestion',
  'Supermercado':
      'Supermarket',
  'Supermercados':
      'Supermarkets',
  'Suplemento':
      'Supplement',
  'Suplemento tipo':
      'Type supplement',
  'Suporte':
      'Support',
  'Suporte Bora':
      'Bora Support',
  'Só dá para marcar até {0} dias à frente.':
      'You can only book up to {0} days ahead.',
  'TALÃO DA COMPRA':
      'PURCHASE RECEIPT',
  'Tamanho da casa':
      'Home size',
  'Taxa de 100% ({0}).':
      '100% fee ({0}).',
  'Taxa de 50% ({0}).':
      '50% fee ({0}).',
  'Taxa de cancelamento: {0}':
      'Cancellation fee: {0}',
  'Taxa de entrega':
      'Delivery fee',
  'Taxa de entrega: {0}':
      'Delivery fee: {0}',
  'Taxa de pedido pequeno':
      'Small order fee',
  'Taxa de saco: €0,10/saco (cobrada após entrega)':
      'Bag fee: €0,10/bag (charged after delivery)',
  'Taxa de serviço':
      'Service fee',
  'Taxa de serviço: ':
      'Service fee: ',
  'Taxa de serviço: incluída no preço dos produtos':
      'Service fee: included in the product prices',
  'Taxas':
      'Fees',
  'Taxas e informações':
      'Fees and information',
  'Telefone':
      'Phone',
  'Telefone MBWay':
      'MBWay phone',
  'Telefone MBWay inválido (formato: +351XXXXXXXXX).':
      'Invalid MBWay phone (format: +351XXXXXXXXX).',
  'Telemóvel':
      'Mobile',
  'Telemóvel português associado à tua conta MBWay (9 dígitos).':
      'Portuguese mobile number linked to your MBWay account (9 digits).',
  'Tenho restaurante, loja ou salão no Bora':
      'I have a restaurant, store or salon on Bora',
  'Tenho um código':
      'I have a code',
  'Tens 15 minutos para confirmar a reserva.':
      'You have 15 minutes to confirm the booking.',
  'Tens a certeza que queres cancelar este pedido?':
      'Are you sure you want to cancel this order?',
  'Tens itens no carrinho de {0}. Queres cancelar e começar novo pedido em {1}?':
      'You have items in your cart from {0}. Do you want to cancel and start a new order at {1}?',
  'Tens um código promocional?':
      'Do you have a promo code?',
  'Tens um restaurante, uma loja ou um salão? Isso é uma parceria e faz-se pelo registo de parceiro.':
      'Do you have a restaurant, a store or a salon? That is a partnership and it is done through partner registration.',
  'Tens uma volta garantida':
      'You have a guaranteed return trip',
  'Tens €{0} de dívida.':
      'You have €{0} of debt.',
  'Tens €{0} em tokens — podes usar até €{1} nesta corrida (máx. {2}%).':
      'You have €{0} in tokens — you can use up to €{1} on this ride (max. {2}%).',
  'Tens €{0} em tokens — podes usar até €{1} neste pedido (máx. {2}%).':
      'You have €{0} in tokens — you can use up to €{1} on this order (max. {2}%).',
  'Tens €{0} em tokens — podes usar até €{1} nesta corrida (no máximo metade dos teus tokens).':
      'You have €{0} in tokens — you can use up to €{1} on this ride (at most half of your tokens).',
  'Tens {0} € em tokens — podes usar até {1} € neste pedido (no máximo metade dos teus tokens).':
      'You have €{0} in tokens — you can use up to €{1} on this order (at most half of your tokens).',
  'Tenta outra data ou junta-te à fila.':
      'Try another date or join the queue.',
  'Tentar de novo':
      'Try again',
  'Tente outro termo de busca.':
      'Try another search term.',
  'Termina o pagamento para a reserva ficar marcada. Se não concluíres em 15 minutos, cancelamos sozinhos e não és cobrado.':
      'Finish the payment for the booking to be confirmed. If you do not complete it within 15 minutes, we cancel it ourselves and you are not charged.',
  'Terminar sessão':
      'Sign out',
  'Termos':
      'Terms',
  'Tipo de cozinha':
      'Cuisine type',
  'Tipo de limpeza':
      'Cleaning type',
  'Tirar foto':
      'Take photo',
  'Tirar foto agora':
      'Take photo now',
  'Toca para abrir.':
      'Tap to open.',
  'Tocar para adicionar foto':
      'Tap to add a photo',
  'Tokens':
      'Tokens',
  'Top':
      'Top',
  'Tornar predefinido':
      'Make default',
  'Tornar principal':
      'Make primary',
  'Total':
      'Total',
  'Total a pagar':
      'Total to pay',
  'Total a pagar (após saldo)':
      'Total to pay (after balance)',
  'Total do pedido':
      'Order total',
  'Total estimado':
      'Estimated total',
  'Total ganho':
      'Total earned',
  'Total €{0}':
      'Total €{0}',
  'Total: {0}':
      'Total: {0}',
  'Trabalhar no Bora':
      'Work at Bora',
  'Trabalho':
      'Work',
  'Transferido para humano.':
      'Transferred to a human.',
  'Trocar':
      'Switch',
  'Trocar de perfil':
      'Switch profile',
  'Tudo o que precisas à distância de um toque':
      'Everything you need one tap away',
  'Um motociclista consegue transportar esta encomenda?':
      'Can a motorbike rider carry this parcel?',
  'Usado por defeito no checkout':
      'Used by default at checkout',
  'Usar GPS do dispositivo':
      'Use the device GPS',
  'Usar a minha localização':
      'Use my location',
  'Usar a minha localização atual':
      'Use my current location',
  'Usar esta morada: "{0}"':
      'Use this address: "{0}"',
  'Usar outro email':
      'Use another email',
  'Usar saldo Bora':
      'Use Bora balance',
  'Última posição há {0} min':
      'Last position {0} min ago',
  'Última posição há {0} s':
      'Last position {0} s ago',
  'Uso os meus (de casa)':
      'I use my own (from home)',
  'Vai logo. Custa um pouco mais.':
      'Goes right away. Costs a little more.',
  'Vais perder a tua posição actual.':
      'You will lose your current position.',
  'Vais receber o pedido de pagamento na app MBWay.':
      'You will get the payment request in the MBWay app.',
  'Validade {0}':
      'Valid until {0}',
  'Valor (€)':
      'Amount (€)',
  'Valor abaixo do mínimo aceite pelo pagamento.':
      'Amount below the minimum accepted for payment.',
  'Valor deve ser maior que a dívida (€{0}).':
      'The amount must be greater than the debt (€{0}).',
  'Valor do talão':
      'Receipt amount',
  'Valor estimado':
      'Estimated amount',
  'Valor estimado da compra':
      'Estimated purchase amount',
  'Valor inválido':
      'Invalid amount',
  'Vamos buscar o carro e entregamos lavado.':
      'We pick up the car and bring it back washed.',
  'Ver as minhas marcações':
      'See my appointments',
  'Ver carrinho · {0} €':
      'View cart · €{0}',
  'Ver detalhe':
      'See details',
  'Ver histórico completo':
      'See full history',
  'Ver no saldo':
      'See in balance',
  'Ver restaurantes':
      'See restaurants',
  'Ver todos':
      'See all',
  'Ver tudo o que há no Bora':
      'See everything on Bora',
  'Ver tudo o que se pode fazer no Bora':
      'See everything you can do on Bora',
  'Verifique o seu email':
      'Check your email',
  'Veículo':
      'Vehicle',
  'Viagem concluída':
      'Trip completed',
  'Viagem em curso':
      'Trip in progress',
  'Viagem em curso · chegada ~{0} min':
      'Trip in progress · arriving in ~{0} min',
  'Volta incluída no pacote — não pagaste nada.':
      'Return trip included in the package — you paid nothing.',
  'Volta mais tarde para ver os restaurantes da tua área.':
      'Come back later to see the restaurants in your area.',
  'Voltar':
      'Back',
  'Voltar a entrar':
      'Sign in again',
  'Voltar a escolher':
      'Choose again',
  'Voltar ao início':
      'Back to start',
  'Vou esperar no carro':
      'I will wait in the car',
  'Válida por 12 horas após a compra — depois disso perdes a volta.':
      'Valid for 12 hours after purchase — after that you lose the return trip.',
  'Válido Segunda a Sexta. Aos fins de semana (sábado e domingo) as corridas não são cobertas pelo plano — paga-se a tarifa normal.':
      'Valid Monday to Friday. At weekends (Saturday and Sunday) rides are not covered by the plan — the normal fare applies.',
  'Válido mais {0}h{1}':
      'Valid for another {0}h{1}',
  'Vê e aceita lavagens perto de ti':
      'See and accept washes near you',
  'Vê o que já fazes e acrescenta actividades':
      'See what you already do and add activities',
  'WhatsApp':
      'WhatsApp',
  'a morada da paragem em casa':
      'the address of the stop at home',
  'a morada de entrega':
      'the delivery address',
  'cerca de {0} min':
      'about {0} min',
  'com {0}':
      'with {0}',
  'desde €6':
      'from €6',
  'do restaurante':
      'from the restaurant',
  'indisponível':
      'unavailable',
  'o local do favor':
      'the errand location',
  'ou regista-te por email':
      'or sign up with email',
  'sem hora':
      'no time set',
  'v1.0 · suporte@boraguarda.com':
      'v1.0 · suporte@boraguarda.com',
  '{0}\nPodes reagendar mais 1 vez.':
      '{0}\nYou can reschedule 1 more time.',
  '{0}  ·  predefinido':
      '{0}  ·  default',
  '{0} + {1} €/km acima de 4 km ({2} € por {3} km extra).':
      '{0} + €{1}/km above 4 km (€{2} for {3} extra km).',
  '{0} + {1} €/km acima de 4 km.':
      '{0} + €{1}/km above 4 km.',
  '{0} chega em ~{1} min':
      '{0} arrives in ~{1} min',
  '{0} chegou':
      '{0} has arrived',
  '{0} copiado':
      '{0} copied',
  '{0} corridas · Segunda a Sexta · 2 por dia útil':
      '{0} rides · Monday to Friday · 2 per working day',
  '{0} de {1} corridas restantes':
      '{0} of {1} rides left',
  '{0} em {1}\n{2}':
      '{0} at {1}\n{2}',
  '{0} está a caminho':
      '{0} is on the way',
  '{0} está quase a chegar':
      '{0} is almost there',
  '{0} km — o valor final é pela distância real.':
      '{0} km — the final amount is based on the actual distance.',
  '{0} limpezas':
      '{0} cleanings',
  '{0} min':
      '{0} min',
  '{0} no carrinho':
      '{0} in the cart',
  'desde {0}':
      'from {0}',
  '{0} pago':
      '{0} paid',
  '{0} pendente':
      '{0} pending',
  '{0} produto{1}':
      '{0} product{1}',
  '{0} reembolsado':
      '{0} refunded',
  '{0} retido':
      '{0} held',
  '{0} tokens':
      '{0} tokens',
  '{0} tokens · -{1} €':
      '{0} tokens · -€{1}',
  'até {0} €':
      'up to €{0}',
  '{0} · {1} avaliações':
      '{0} · {1} reviews',
  '{0} × {1} adicionado ao carrinho':
      '{0} × {1} added to the cart',
  '{0} •••• {1} é agora o cartão principal.':
      '{0} •••• {1} is now the primary card.',
  '{0}-{1} min':
      '{0}-{1} min',
  'À espera da confirmação do MB Way. Abre a app do teu banco e confirma o pagamento — só depois começamos a procurar motorista.':
      'Waiting for MB Way confirmation. Open your bank app and confirm the payment — only then do we start looking for a driver.',
  'À procura de estafeta':
      'Looking for a courier',
  'Às':
      'At',
  'Área do Cliente':
      'Customer Area',
  'É só uma estimativa — pagas o valor exato do talão.':
      'It is only an estimate — you pay the exact amount on the receipt.',
  '2,50 € base + {0} € por {1} km extra':
      '€2.50 base + €{0} for {1}km extra',
  '€3 retidos no cartão para garantir reserva.':
      '€3 held on the card to secure the booking.',
  '{0} € base + {1} € por {2}km extra':
      '€{0} base + €{1} for {2}km extra',
  '{0} € disponíveis no Saldo Bora — imediato.':
      '€{0} available in your Bora Balance — instant.',
  '€{0} pré-pagamento':
      '€{0} prepayment',
  '€{0} saldo livre + {1} tokens (≈€{2})':
      '€{0} free balance + {1} tokens (≈€{2})',
  '← Voltar à escolha de perfil':
      '← Back to profile choice',
  '≈ {0} h de serviço':
      '≈ {0} h of service',
  '★ {0} ({1}) · {2} limpezas':
      '★ {0} ({1}) · {2} cleanings',
  '★ {0} · {1} limpezas':
      '★ {0} · {1} cleanings',
  '⚡  Expresso':
      '⚡  Express',
  '📅 Encomenda para {0}/{1} às {2}:{3}{4}':
      '📅 Order for {0}/{1} at {2}:{3}{4}',
  // pedido-agendado-pronto (03/12/2026): as duas horas no cartão da loja.
  '📅 Encomenda para {0}/{1}{2}': '📅 Order for {0}/{1}{2}',
  'Entrega ao cliente às {0}': 'Delivery to customer at {0}',
  'Entrega ao cliente às {0} · Ter PRONTO às {1}':
      'Delivery to customer at {0} · Have it READY by {1}',
  // 03/12/2026 pedido-agendado-pronto (adendo): secção Agendados da loja.
  'Agendados ({0})': 'Scheduled ({0})',
  'Faltam {0} min para ter PRONTO': '{0} min left to have it READY',
  'Faltam {0} h {1} min para ter PRONTO': '{0} h {1} min left to have it READY',
  'Já devia estar PRONTO ({0})': 'Should already be READY ({0})',
  '🕐  Normal':
      '🕐  Normal',
  '🛍️ Saco plástico — {0}× {1} €':
      '🛍️ Plastic bag — {0}× €{1}',
  // Denunciar conteudo (2026-09-08, missao ios-lancamento) — directriz 1.2.
  'Denunciar':
      'Report',
  'Denúncia':
      'Report',
  'Diga o que se passou. A denúncia vai para o suporte do Bora, que a analisa e responde.':
      'Tell us what happened. Your report goes to Bora support, who review it and reply.',
  'Linguagem ofensiva ou insultos':
      'Offensive language or insults',
  'Ameaças ou assédio':
      'Threats or harassment',
  'Conteúdo sexual ou impróprio':
      'Sexual or inappropriate content',
  'Fraude ou burla':
      'Fraud or scam',
  'Outro motivo':
      'Another reason',
  // Bloquear uma pessoa (2026-09-10) — directriz 1.2.
  'Denunciar ou bloquear':
      'Report or block',
  'Bloquear esta pessoa':
      'Block this person',
  'Desbloquear esta pessoa':
      'Unblock this person',
  'Desbloquear':
      'Unblock',
  'Deixas de ver as mensagens desta pessoa.':
      'You will stop seeing this person’s messages.',
  'Voltas a ver as mensagens desta pessoa.':
      'You will see this person’s messages again.',
  'Pessoa bloqueada.':
      'Person blocked.',
  'Pessoa desbloqueada.':
      'Person unblocked.',
  'Não foi possível concluir. Tenta outra vez.':
      'Could not complete. Please try again.',
  'Bloqueaste esta pessoa. Não vês as mensagens dela nem lhe podes escrever.':
      'You blocked this person. You cannot see their messages or write to them.',

  // ── Pagamento com cartão (missão pagamento-cartao-2026-09-22) ─────────────
  'Pago':
      'Paid',
  'cartão':
      'card',
  'Trocar de cartão':
      'Use another card',
  'Outro método':
      'Another payment method',
  'Escolher outro método':
      'Choose another payment method',
  'Tentar outra vez':
      'Try again',
  'O pagamento não foi concluído':
      'The payment was not completed',
  'O teu banco não confirmou':
      'Your bank did not confirm',
  'A confirmação de segurança do banco não chegou ao fim. A corrida não foi pedida e não foste cobrado.':
      'The security check from your bank was not completed. The ride was not requested and you were not charged.',
  'O MB Way não foi aprovado':
      'MB Way was not approved',
  'Não aprovaste o pagamento a tempo na app do teu banco. A corrida não foi pedida e não foste cobrado.':
      'You did not approve the payment in time in your bank app. The ride was not requested and you were not charged.',
  'Voltaste de um pagamento. Vê o estado do teu pedido no ecrã dele.':
      'You are back from a payment. Check your order status on its screen.',
  // parceiro-edita-pedido (2026-09-22)
  'Pagas menos {0} na entrega.':
      'You pay {0} less on delivery.',
  'Foram devolvidos {0} ao teu cartão.':
      '{0} was refunded to your card.',
  'Foram devolvidos {0} à tua carteira Bora.':
      '{0} was refunded to your Bora wallet.',
  'Produto em falta':
      'Item unavailable',
  'Falta pagar o que acrescentaste':
      'Pay for what you added',
  'A loja quer acrescentar ao teu pedido':
      'The store wants to add to your order',
  'Total novo: {0}':
      'New total: {0}',
  'Pagar diferença':
      'Pay the difference',
  'Aceitar':
      'Accept',
  'O pedido já saiu da loja — ficou como estava.':
      'The order has already left the store — it stays as it was.',
  'Esta proposta já foi respondida.':
      'This proposal has already been answered.',
  'Recusado. O pedido fica como estava.':
      'Declined. Your order stays as it was.',
  'Aceite. A loja vai juntar ao teu pedido.':
      'Accepted. The store will add it to your order.',
  'Não foi possível cobrar. Tenta outra vez.':
      'We could not charge you. Please try again.',
  'Pago. A loja vai juntar ao teu pedido.':
      'Paid. The store will add it to your order.',
  'Confirma o pagamento na app MB WAY.':
      'Confirm the payment in the MB WAY app.',
  'O MB WAY não foi confirmado. Podes tentar outra vez.':
      'MB WAY was not confirmed. You can try again.',
  'O pagamento ainda não ficou confirmado.':
      'The payment is not confirmed yet.',

  // D2 (ronda-fecho 2026-09-23): DL 24/2014 no checkout — obrigação de pagar + livre resolução.
  'Encomenda com obrigação de pagar': 'Order with obligation to pay',
  'Pagar {0} em dinheiro': 'Pay {0} in cash',
  'Ao confirmar, fazes uma encomenda com obrigação de pagar. 14 dias de livre resolução, exceto bens perecíveis (comida e bebida), produtos abertos ou personalizados e serviços já prestados (DL 24/2014).':
      'By confirming, you place an order with an obligation to pay. 14-day right of withdrawal, except perishable goods (food and drink), opened or personalised products and services already performed (Decree-Law 24/2014).',
  'Ao confirmar, fazes um pedido de serviço com obrigação de pagar. Tens 14 dias de livre resolução até o serviço começar; depois de iniciado com o teu acordo, não há direito de resolução (DL 24/2014).':
      'By confirming, you place a service request with an obligation to pay. You have 14 days to withdraw until the service starts; once it has started with your agreement, there is no right of withdrawal (Decree-Law 24/2014).',
  'Ao confirmar, fazes uma marcação com obrigação de pagar para uma data certa. Não há direito de livre resolução em serviços com data marcada; aplicam-se as regras de cancelamento indicadas acima (DL 24/2014, art. 17.º).':
      'By confirming, you make a booking with an obligation to pay for a specific date. There is no right of withdrawal for services on a set date; the cancellation rules shown above apply (Decree-Law 24/2014, art. 17).',
  'Ao confirmar, pedes uma corrida com obrigação de pagar. O serviço começa de imediato com o teu acordo, pelo que não há direito de livre resolução (DL 24/2014).':
      'By confirming, you request a ride with an obligation to pay. The service starts immediately with your agreement, so there is no right of withdrawal (Decree-Law 24/2014).',
  // [Ida-e-volta marcada · 23/09]
  'A volta também ficou marcada.':
      'Your return ride is booked too.',
  'Chamo quando terminar':
      'I\'ll call when I\'m done',
  'E a volta?':
      'And the return?',
  'Fica a volta garantida. Quando acabares, carregas em "Chamar a volta".':
      'Your return is guaranteed. When you\'re done, tap "Call the return".',
  'Hora da volta':
      'Return time',
  'Ida e volta marcadas e pagas. Já estamos à procura de motorista.':
      'Round trip booked and paid. We\'re already looking for a driver.',
  'Ida e volta marcadas.':
      'Round trip booked.',
  'Ida e volta marcadas. Pagas o pacote em dinheiro ao motorista da ida.':
      'Round trip booked. You pay the package in cash to the outbound driver.',
  'Ida às {0}.':
      'Outbound at {0}.',
  'Marcar hora da volta':
      'Book a return time',
  'Pacote ida e volta marcado. Pagas o pacote todo agora; se a ida for cancelada ou ficar sem motorista, devolvemos tudo.':
      'Booked round-trip package. You pay the whole package now; if the outbound ride is cancelled or gets no driver, we refund everything.',
  'Quando terminares, carrega em "Chamar a volta".':
      'When you\'re done, tap "Call the return".',
  'Um motorista vem buscar-te a essa hora.':
      'A driver will pick you up at that time.',
  'Volta às {0}':
      'Return at {0}',
  'A volta tem de ser pelo menos 30 minutos depois da ida.':
      'The return must be at least 30 minutes after the outbound ride.',
  'A volta tem de ser no máximo 12 horas depois da ida.':
      'The return must be at most 12 hours after the outbound ride.',
  // [Volta marcada depois da compra · 24/09] A cliente que queria ir às 16h36 e voltar
  // às 21h40 não tinha onde o dizer no pedido feito na hora.
  'Para esta hora pede já — e marcas a volta logo a seguir.':
      'For this time, request it now — and book the return right after.',
  'Pedir já':
      'Request now',
  'Não deu para marcar a volta a essa hora. A tua volta está garantida à mesma — chama-a quando quiseres.':
      'We couldn\'t book the return for that time. Your return is guaranteed anyway — call it whenever you want.',
  'Volta marcada para as {0}. Vamos procurar motorista a tempo.':
      'Return booked for {0}. We\'ll find a driver in time.',
  'Ida do pacote':
      'Package outbound',
  'Ida do pacote · a volta ainda não está marcada':
      'Package outbound · the return isn\'t booked yet',
  'Volta do pacote':
      'Package return',
  'Volta do pacote (a ida já passou)':
      'Package return (the outbound ride is done)',
  // [Ficha legal · 23/09] Recibo da viagem TVDE (taxa de intermediação).
  'O recibo fica disponível quando a viagem terminar.':
      'The receipt is available once the ride ends.',
  'Não foi possível abrir o recibo. Tenta de novo.':
      'Couldn\'t open the receipt. Please try again.',
  'Recibo enviado para o teu e-mail.':
      'Receipt sent to your email.',
  'Não foi possível enviar o recibo.':
      'Couldn\'t send the receipt.',
  'Recibo da viagem':
      'Ride receipt',
  'N.º':
      'No.',
  'Serviço de transporte (motorista)':
      'Transport service (driver)',
  'Taxa de intermediação Bora':
      'Bora intermediation fee',
  'Valor da viagem':
      'Ride amount',
  'Descontos (tokens / crédito)':
      'Discounts (tokens / credit)',
  'Total pago':
      'Total paid',
  'Recibo de viagem. Não substitui fatura: a fatura é emitida por software certificado.':
      'Ride receipt. Not an invoice: the invoice is issued by certified software.',
  'Enviar por e-mail':
      'Send by email',
  'Recibo':
      'Receipt',
  'Viagem incluída num pacote ou assinatura já pago.':
      'Ride included in a package or subscription already paid.',
  'Viagem com ajuste de pacote ida-e-volta: a divisão entre motorista e Bora está no teu extrato de pacote.':
      'Round-trip package ride: the split between driver and Bora is in your package statement.',
  // Favores: pergunta de compra no pedido (f194d7de, 27/09).
  'O estafeta tem de comprar alguma coisa?':
      'Does the courier need to buy anything?',
  'Sim, há compra':
      'Yes, there is a purchase',
  'Não, só um recado':
      'No, just an errand',
  'Ex.: comprar algo na loja — o estafeta adianta e tu pagas o talão.':
      'E.g. buying something at a shop — the courier pays upfront and you pay the receipt.',
  // [Mudar destino 30/09]
  '(mínimo por mudança)':
      '(minimum per change)',
  'A calcular…':
      'Calculating…',
  'A corrida já não permite mudar o destino.':
      'This ride can no longer change its destination.',
  'Abre o MBWay e confirma para mudar o destino.':
      'Open MB WAY and confirm to change the destination.',
  'Cobramos {0} no cartão agora. O destino só muda depois de o pagamento passar.':
      'We charge {0} to your card now. The destination only changes once the payment goes through.',
  'Cobramos {0} por MB Way agora. O destino só muda depois de confirmares no MB Way.':
      'We charge {0} via MB WAY now. The destination only changes after you confirm in MB WAY.',
  'Cobras {0} da mudança de destino, em dinheiro, no fim.':
      'Collect {0} for the destination change, in cash, at the end.',
  'Como se calcula: {0} até {1} km + {2} por km a mais. As paragens pagam-se à parte.':
      'How it is calculated: {0} up to {1} km + {2} per extra km. Stops are paid separately.',
  'Destino mudado. O preço fica igual.':
      'Destination changed. The price stays the same.',
  'Destino mudado. Pagas mais {0}.':
      'Destination changed. You pay {0} more.',
  'Destino novo':
      'New destination',
  'Escolhe o destino novo. Vês o preço antes de confirmar.':
      'Choose the new destination. You see the price before confirming.',
  'Esse destino fica demasiado longe.':
      'That destination is too far away.',
  'Já está no total a cobrar: {0} de mudança de destino.':
      'Already included in the total to collect: {0} for the destination change.',
  'Mais perto: o preço combinado ficou igual.':
      'Closer: the agreed price stayed the same.',
  'Mudança de destino':
      'Destination change',
  'Mudar destino':
      'Change destination',
  'Mudar destino não está disponível de momento.':
      'Changing the destination is not available right now.',
  'Novo destino: {0}':
      'New destination: {0}',
  'Novo destino: {0} · ganhas mais {1}':
      'New destination: {0} · you earn {1} more',
  'Novo destino: {0} · o teu ganho fica igual':
      'New destination: {0} · your earnings stay the same',
  'Não foi possível mudar o destino.':
      'Could not change the destination.',
  'Não há nada a pagar.':
      'There is nothing to pay.',
  'Não pagas mais nada':
      'You pay nothing more',
  'Não recebemos a confirmação do pagamento. O destino não mudou.':
      'We did not receive the payment confirmation. The destination did not change.',
  'O destino novo fica mais perto ({0} km no total, combinados {1} km).':
      'The new destination is closer ({0} km in total, {1} km agreed).',
  'O preço fica igual e não há devolução.':
      'The price stays the same and there is no refund.',
  'O preço mudou entretanto. Abre outra vez para veres o preço novo.':
      'The price changed in the meantime. Open it again to see the new price.',
  'Pagamento devolvido — o destino não mudou.':
      'Payment refunded — the destination did not change.',
  'Pagas mais {0}':
      'You pay {0} more',
  'Pagas {0} a mais ao motorista, em dinheiro, no fim da viagem.':
      'You pay the driver {0} more, in cash, at the end of the trip.',
  'Pela tabela a diferença seria {0}; cada mudança para mais longe tem o mínimo de {1}.':
      'By the fare table the difference would be {0}; each change to somewhere farther has a minimum of {1}.',
  'Preço combinado':
      'Agreed price',
  'Preço novo':
      'New price',
  'Preço para {0} km: {1}; combinado: {2}; diferença +{3}.':
      'Price for {0} km: {1}; agreed: {2}; difference +{3}.',
  '{0} km já feitos + {1} km até ao destino novo = {2} km':
      '{0} km already driven + {1} km to the new destination = {2} km',
  '{0} → {1}: {2} km feitos + {3} km = {4} km (combinados {5} km).':
      '{0} → {1}: {2} km driven + {3} km = {4} km ({5} km agreed).',
  'Não conseguimos calcular a rota até esse destino. Tenta outra vez.':
      'We could not calculate the route to that destination. Please try again.',
  'Ainda não temos a posição do carro. Tenta daqui a um minuto.':
      'We do not have the position of the car yet. Try again in a minute.',
  // 2026-10-06 — Bora Motorista por descobrir (caso Beatriz).
  'Esta categoria ainda não está liberada para ti.':
      'This category is not unlocked for you yet.',
  'Não consegui enviar o pedido. Tenta de novo.':
      'I could not send the request. Please try again.',
  'Nova categoria': 'New category',
  'Nova\ncategoria': 'New\ncategory',
  'Pedido enviado!': 'Request sent!',
  'Há uma categoria nova à tua espera': 'A new category is waiting for you',
  'Estamos a analisar o teu pedido. Assim que for aprovado, a categoria aparece na tua página inicial.':
      'We are reviewing your request. As soon as it is approved, the category will appear on your home page.',
  'Desta vez o teu pedido não foi aprovado. Podes voltar a pedir quando quiseres.':
      'Your request was not approved this time. You can ask again whenever you like.',
  'É exclusiva e o acesso é dado um a um. Deixa o teu nome e telefone e pede para a descobrir.':
      'It is exclusive and access is given one by one. Leave your name and phone number and ask to discover it.',
  'Escreve o teu nome.': 'Enter your name.',
  'Escreve um telefone válido.': 'Enter a valid phone number.',
  'Pedir para descobrir': 'Ask to discover',
  'Escreve-nos para suporte@boraguarda.com':
      'Write to us at suporte@boraguarda.com',
  // 07/10/2026: missão maiores-18 — tabaco/álcool, documento na entrega.
  'Só para maiores de 18 anos':
      'Adults only (18+)',
  'Este pedido tem artigos para maiores de 18: terás de mostrar documento de identificação ao estafeta.':
      'This order has 18+ items: you will need to show an ID to the courier.',
  'Só para maiores de 18 anos. O estafeta pede documento na entrega.':
      'Adults only (18+). The courier will ask for an ID on delivery.',
  'Pedido enviado para cancelamento; o suporte trata do resto.':
      'Order sent for cancellation; support will handle the rest.',
  'Não entregar os artigos +18?':
      'Do not hand over the 18+ items?',
  'O pedido vai para cancelamento e o suporte trata do resto. Não entregues os artigos +18 ao cliente.':
      'The order goes to cancellation and support handles the rest. Do not hand the 18+ items to the customer.',
  'Confirmar recusa':
      'Confirm refusal',
  'Pedido +18 — verificar idade':
      '18+ order — check age',
  'Este pedido tem tabaco ou bebidas alcoólicas. Pede o documento de identificação ao cliente antes de entregar.':
      'This order has tobacco or alcohol. Ask the customer for an ID before handing it over.',
  'Vi o documento, tem 18 ou mais':
      'I saw the ID, 18 or older',
  'Não mostrou documento / é menor':
      'No ID shown / under 18',
  'Pede documento de identificação na entrega.':
      'Ask for an ID on delivery.',
  'Este pedido não está atribuído a ti.':
      'This order is not assigned to you.',
  'Esta entrega já não está em curso. Fecha e confirma em Pedidos.':
      'This delivery is no longer in progress. Close and check in Orders.',
  'Pedido não encontrado. Fecha e tenta de novo.':
      'Order not found. Close and try again.',
  'A tua sessão expirou. Entra outra vez.':
      'Your session expired. Sign in again.',
  'Não foi possível registar a verificação. Tenta de novo.':
      'Could not record the check. Try again.',
  'Sem ligação ao servidor. Tenta de novo.':
      'No connection to the server. Try again.',
  // Cartão "Ativar notificações" na web (cliente e parceiro), 07/10/2026.
  'Recebe avisos do teu pedido': 'Get updates about your order',
  'Recebe os pedidos novos': 'Get new orders',
  'Ativa as notificações para saberes quando o pedido está a caminho, mesmo com a Bora fechada.':
      'Turn on notifications to know when your order is on its way, even with Bora closed.',
  'Ativa as notificações para o navegador avisar quando entra um pedido, mesmo com o painel fechado.':
      'Turn on notifications so the browser alerts you when an order comes in, even with the panel closed.',
  'As notificações estão bloqueadas neste navegador. Ativa-as nas definições do site e volta a abrir a Bora.':
      'Notifications are blocked in this browser. Enable them in the site settings and open Bora again.',
  'No iPhone só funciona com a Bora instalada no ecrã principal.':
      'On iPhone this only works with Bora installed on the Home Screen.',
  'Não ficou ativo. Tenta de novo ou verifica as permissões do navegador.':
      'It did not turn on. Try again or check the browser permissions.',
  'Ativar notificações': 'Turn on notifications',
  'A ativar…': 'Turning on…',
  // 07/10/2026: Bora Assistente (chat de compras, cartoes, memoria, perfil).
  '+18: o estafeta pede documento na entrega.': '+18: the courier will ask for ID on delivery.',
  'A conversa actual fica guardada no teu histórico. Começar de novo?': 'The current conversation stays in your history. Start over?',
  'A minha memória': 'My memory',
  'A ouvir…': 'Listening…',
  'A partilhar — pára sozinho quando ele chegar.': 'Sharing — stops by itself when they arrive.',
  'A tua poupança e a tua memória': 'Your savings and your memory',
  'Ainda não guardei nada': 'I haven\'t saved anything yet',
  'Apagar tudo': 'Delete everything',
  'Apagar tudo?': 'Delete everything?',
  'Bora Assistente': 'Bora Assistant',
  'Chegaste ao limite de mensagens de hoje. Amanhã há mais.': 'You reached today\'s message limit. More tomorrow.',
  'Começar de novo': 'Start over',
  'Compara preços nas lojas da Guarda e enche o carrinho por ti.': 'Compares prices across Guarda stores and fills your cart for you.',
  'Comprar: {0}': 'Buy: {0}',
  'Confirmar lista': 'Confirm list',
  'Corrigir artigo': 'Fix item',
  'Ditado por voz não disponível neste aparelho.': 'Voice dictation is not available on this device.',
  'Ditar por voz': 'Dictate by voice',
  'Dividir em 2 lojas': 'Split across 2 stores',
  'Diz-me o que precisas': 'Tell me what you need',
  'Encher o carrinho': 'Fill the cart',
  'Enviar foto da lista': 'Send a photo of the list',
  'Escreve a lista, dita por voz ou manda uma foto. Eu procuro nas lojas da Guarda e mostro-te onde fica mais barato.': 'Type your list, dictate it or send a photo. I search the stores in Guarda and show you where it is cheapest.',
  'Escreve a tua lista…': 'Type your list…',
  'Esta proposta já não está disponível.': 'This proposal is no longer available.',
  'Esta proposta não tem artigos.': 'This proposal has no items.',
  'Expresso · até {0} min': 'Express · up to {0} min',
  'Favores indisponíveis de momento.': 'Favours are unavailable right now.',
  'Fechada agora': 'Closed right now',
  'Inicia sessão para falar com o assistente.': 'Sign in to talk to the assistant.',
  'Isto não está em nenhuma loja da app — um estafeta vai buscar por ti.': 'This is not in any store on the app — a courier will fetch it for you.',
  'Já poupaste {0}': 'You\'ve saved {0} so far',
  'Li isto na tua lista — confirma ou corrige:': 'I read this on your list — confirm or fix it:',
  'Marca preferida': 'Preferred brand',
  'Mercado': 'Market',
  'Normal · até {0} min': 'Standard · up to {0} min',
  'Nota': 'Note',
  'Nova conversa': 'New conversation',
  'Nunca substituir': 'Never substitute',
  'Não consegui apagar. Tenta outra vez.': 'I couldn\'t delete it. Try again.',
  'Não consegui ler a foto.': 'I couldn\'t read the photo.',
  'Não consegui meter os artigos no carrinho.': 'I couldn\'t add the items to the cart.',
  'Não consegui responder agora. Tenta outra vez.': 'I couldn\'t answer right now. Try again.',
  'Não foi possível carregar. Tenta outra vez.': 'Could not load. Try again.',
  'O assistente esquece o que sabe sobre ti. Os teus pedidos ficam.': 'The assistant forgets what it knows about you. Your orders stay.',
  'O assistente está desligado de momento.': 'The assistant is switched off right now.',
  'O de sempre': 'The usual',
  'O estafeta adianta até {0}; acertas pelo talão.': 'The courier advances up to {0}; you settle by the receipt.',
  'O que o assistente aprendeu contigo. Podes apagar o que quiseres.': 'What the assistant learned with you. Delete whatever you like.',
  'Orçamento habitual': 'Usual budget',
  'Parar': 'Stop',
  'Parceiro': 'Partner',
  'Parecido — confirma': 'Similar — please confirm',
  'Partilhar a minha localização com o estafeta enquanto ele chega': 'Share my location with the courier while they are on the way',
  'Partilhar a minha localização com o motorista enquanto ele chega': 'Share my location with the driver while they are on the way',
  'Passei a conversa ao suporte humano (ticket #{0}).': 'I handed the conversation to human support (ticket #{0}).',
  'Passei a conversa ao suporte humano.': 'I handed the conversation to human support.',
  'Pedir como Favor': 'Request as a Favour',
  'Poupança proposta: {0} · pedidos pelo assistente: {1}': 'Savings proposed: {0} · orders via the assistant: {1}',
  'Poupas {0} face à loja mais cara': 'You save {0} vs. the priciest store',
  'Poupas {0} face à melhor loja sozinha (2 entregas)': 'You save {0} vs. the best single store (2 deliveries)',
  'Quando pedires "o de sempre" ou uma marca, fica aqui.': 'When you ask for "the usual" or a brand, it shows up here.',
  'Restam {0} mensagens hoje': '{0} messages left today',
  'Restrição alimentar': 'Dietary restriction',
  'Sacos': 'Bags',
  'Sem ligação. Verifica a internet e tenta outra vez.': 'No connection. Check the internet and try again.',
  'Sem permissão de localização. Ativa-a nas definições do telemóvel para partilhares onde estás.': 'No location permission. Enable it in the phone settings to share where you are.',
  'Sem {0} ({1}×) nesta loja': 'No {0} ({1}×) at this store',
  'Substituir por': 'Substitute with',
  'Só enquanto ele vem a caminho. Podes desligar quando quiseres.': 'Only while they are on the way. You can switch it off whenever you like.',
  'Tem {0}% da tua lista': 'Has {0}% of your list',
  'Tirar foto da lista': 'Take a photo of the list',
  'a pensar…': 'thinking…',
  '{0} artigos no carrinho': '{0} items in the cart',
  '{0}× {1}': '{0} × {1}',
  // 07/10/2026: rastreio em tempo real (tocar no carro: ETA).
  'Chega em ~{0} min': 'Arrives in ~{0} min',
  'A calcular o tempo de chegada…': 'Calculating arrival time…',
  // 10/10/2026: consentimento da chamada de reforço (perfil do estafeta).
  'Aceito chamadas de reforço quando estou desligado': 'I accept backup calls when I am offline',
  'Se nenhum estafeta ligado aceitar um pedido, a Bora pode chamar-te mesmo desligado, das 8h às 23h, no máximo 3 vezes por dia. Recusar nunca te prejudica.': 'If no online courier accepts an order, Bora may call you even when you are offline, between 8h and 23h, at most 3 times a day. Declining never counts against you.',
  'Não foi possível guardar. Tenta outra vez.': 'Could not save. Try again.',
  // 26/10/2026: melhorias-paridade.
  'Entrar ou criar conta': 'Sign in or create an account',
  'Para finalizar o pedido, entra na tua conta ou cria uma — o teu carrinho fica guardado.': 'To finish your order, sign in or create an account — your cart is kept.',
  'Ver a app sem conta': 'Browse without an account',
  'De momento é preciso entrar para ver a app.': 'For now you need to sign in to browse the app.',
  'calculada no fim': 'calculated at checkout',
  'Total sem a taxa de serviço': 'Total without the service fee',
  'Estás a ver a Bora sem conta.': 'You are browsing Bora without an account.',
  'Entra para veres os teus pedidos, o saldo e as reservas.': 'Sign in to see your orders, balance and reservations.',
  'Fechado · volta às {0}': 'Closed · back at {0}',
  'Fechado de momento': 'Closed for now',
  'Fechado · abre às {0}': 'Closed · opens at {0}',
  'Fechado · abre amanhã às {0}': 'Closed · opens tomorrow at {0}',
  'Fechado · abre {0} às {1}': 'Closed · opens {0} at {1}',
  'segunda': 'Monday',
  'terça': 'Tuesday',
  'quarta': 'Wednesday',
  'quinta': 'Thursday',
  'sexta': 'Friday',
  'sábado': 'Saturday',
  'domingo': 'Sunday',
  'Lojas abertas parecidas': 'Similar shops open now',
  'De momento não há lojas parecidas abertas.': 'No similar shops are open right now.',
  'Aberto': 'Open',
  'Ver lojas abertas parecidas': 'See similar open shops',
  'Entregar em': 'Deliver to',
  'Escolhe a morada de entrega': 'Choose the delivery address',
  'Nota para a loja ou o estafeta (opcional)': 'Note for the shop or the courier (optional)',
  'Ex.: sem cebola; tocar no 2.º esquerdo': 'E.g.: no onion; ring 2nd floor left',
  'Substituir o carrinho?': 'Replace your cart?',
  'Já tens artigos no carrinho. Se continuares, são trocados pelos do pedido anterior.': 'You already have items in your cart. If you continue, they will be replaced by the previous order.',
  'Já tens artigos de {0} no carrinho. Se continuares, são trocados pelos do pedido anterior.': 'You already have items from {0} in your cart. If you continue, they will be replaced by the previous order.',
  'Manter o carrinho': 'Keep my cart',
  'Substituir': 'Replace',
  // 26/10/2026: chaves antigas com o euro à frente mantidas (outros ecrãs e testes ainda as pedem).
  'Inclui €{0} de dívida anterior': 'Includes €{0} of previous debt',
  'Pagamento em dinheiro só até {0}. Este pedido fica em €{1}. Escolhe Cartão ou MBWay.':
      'Cash payment only up to {0}. This order comes to €{1}. Choose Card or MBWay.',
  '\nSaldo após: €{0}':
      '\nBalance after: €{0}',
  'Adicionar ao carrinho · €{0}':
      'Add to cart · €{0}',
  'Até 50% desconto no checkout · ≈€{0}':
      'Up to 50% off at checkout · ≈€{0}',
  'Disponível: €{0}':
      'Available: €{0}',
  'Entregar no apartamento (+€1.50)':
      'Deliver to the apartment (+€1.50)',
  'Enviámos um pedido de €{0} para o teu telemóvel.\nAbre o MBWay e confirma.':
      'We sent a request for €{0} to your phone.\nOpen MBWay and confirm.',
  'Inclui €{0} de taxa base (até 4 km)':
      'Includes €{0} base fee (up to 4 km)',
  'Leva ~€{0} em dinheiro para a compra. O estafeta confirma o valor exato no talão.':
      'Bring ~€{0} in cash for the purchase. The courier confirms the exact amount on the receipt.',
  'Pagamento em dinheiro: não há reembolso a fazer.\n\nA tua conta ficará com uma dívida de €{0} (taxa de cancelamento). O valor será descontado automaticamente na tua próxima compra.':
      'Cash payment: there is no refund to make.\n\nYour account will carry a debt of €{0} (cancellation fee). The amount will be deducted automatically on your next purchase.',
  'Pagar dívida agora (€{0})':
      'Pay debt now (€{0})',
  'Para a compra, o cartão pode segurar ~€{0} como garantia (estimativa ×1,2). Pagas só o valor do talão — o resto é libertado.':
      'For the purchase, the card may hold ~€{0} as a guarantee (estimate ×1,2). You only pay the amount on the receipt — the rest is released.',
  'Pedido cancelado. Taxa de €{0} descontada na próxima compra.':
      'Order cancelled. €{0} fee deducted on your next purchase.',
  'Pedido cancelado. Taxa: €{0}.':
      'Order cancelled. Fee: €{0}.',
  'Recebeste €{0} de cashback no teu Saldo Bora!':
      'You received €{0} cashback in your Bora Balance!',
  'Tens €{0} em tokens — podes usar até €{1} neste pedido (no máximo metade dos teus tokens).':
      'You have €{0} in tokens — you can use up to €{1} on this order (at most half of your tokens).',
  'Ver carrinho · €{0}':
      'View cart · €{0}',
  '{0} + €{1}/km acima de 4 km (€{2} por {3} km extra).':
      '{0} + €{1}/km above 4 km (€{2} for {3} extra km).',
  '{0} + €{1}/km acima de 4 km.':
      '{0} + €{1}/km above 4 km.',
  '{0} tokens · -€{1}':
      '{0} tokens · -€{1}',
  '€2.50 base + €{0} por {1}km extra':
      '€2.50 base + €{0} for {1}km extra',
  '€{0} base + €{1} por {2}km extra':
      '€{0} base + €{1} for {2}km extra',
  '€{0} disponíveis no Saldo Bora — imediato.':
      '€{0} available in your Bora Balance — instant.',
  '🛍️ Saco plástico — {0}× €{1}':
      '🛍️ Plastic bag — {0}× €{1}',
  // 26/10/2026: chaves antigas com o euro à frente mantidas (outros ecrãs e testes ainda as pedem).
  'Pago: €{0} — valor total do serviço. Não há mais nada a pagar na loja.':
      'Paid: €{0} — full service amount. There is nothing else to pay at the store.',
  'Preço indisponível': 'Price unavailable',
  // 29/10/2026 (missao-geral, adendo 4 + paridade pequena):
  // tool/l10n/traducoes/pt-en-27-adendo-4-paridade-pequenos.json.
  'Talheres e guardanapos':
      'Cutlery and napkins',
  'Preciso de talheres e guardanapos':
      'I need cutlery and napkins',
  'Se não precisares, poupas plástico e ajudas a loja. Só enviamos se pedires.':
      'If you don\'t need them, you save plastic and help the store. We only send them if you ask.',
  'Com que nota vais pagar?':
      'Which note will you pay with?',
  'Valor certo':
      'Exact amount',
  'Avisamos o estafeta, mas o troco depende dele. Se puderes, paga com o valor certo.':
      'We let the courier know, but the change is up to them. If you can, pay the exact amount.',
  'Andar, porta ou código (opcional)':
      'Floor, door or code (optional)',
  'Ex.: 2.º Dto · porta azul · código 1234':
      'E.g. 2nd floor right · blue door · code 1234',
  'Aberto agora':
      'Open now',
  'Nenhuma loja com estes filtros. Tira um filtro para ver mais.':
      'No store matches these filters. Remove a filter to see more.',
  'Juntar mais':
      'Add more',
  'Juntar {0}':
      'Add {0}',
  'Pedido recebido':
      'Order received',
  'Pedido enviado à loja':
      'Order sent to the store',
  'A preparar o teu pedido':
      'Preparing your order',
  'A loja está a preparar':
      'The store is preparing it',
  'Pronto para levantares':
      'Ready for pickup',
  'O estafeta vai às compras':
      'The courier is shopping',
  'Estafeta a caminho da loja':
      'Courier on the way to the store',
  'O estafeta já tem o teu pedido':
      'The courier has your order',
  'O estafeta vai a caminho':
      'The courier is on the way',
  'Pedido entregue':
      'Order delivered',
  'Pedido recusado':
      'Order declined',
  'Pedido cancelado':
      'Order cancelled',
  'Tirada às {0}':
      'Taken at {0}',
  'Foto da entrega':
      'Delivery photo',
  'Tens {0} min para pedir uma troca à loja. Se preferires ficar sem ele, não precisas de fazer nada.':
      'You have {0} min to ask the store for a swap. If you\'d rather go without it, you don\'t have to do anything.',
  'Faltam {0}':
      '{0} left',
  'Pedir troca':
      'Ask for a swap',
  'Ficar sem ele':
      'Go without it',
  'Os meus habituais':
      'My regulars',
  'Repetir':
      'Repeat',
  'Foto do prato (opcional)':
      'Photo of the dish (optional)',
  'Não foi possível abrir a foto.':
      'Couldn\'t open the photo.',
  'Avaliação gravada, mas a foto não seguiu.':
      'Rating saved, but the photo wasn\'t sent.',
  'Foto do prato':
      'Photo of the dish',
  'Vegetariano':
      'Vegetarian',
  'Picante':
      'Spicy',
  'Sem glúten':
      'Gluten-free',
  'Não consegui localizar a loja ou a entrega. Escolhe uma sugestão da lista ou acrescenta a cidade (ex.: Guarda).':
      'I could not locate the store or the delivery. Choose a suggestion from the list or add the city (e.g.: Guarda).',
  'Não consegui localizar {0}. Escolhe uma sugestão da lista ou acrescenta a cidade (ex.: Guarda).':
      'I could not locate {0}. Choose a suggestion from the list or add the city (e.g.: Guarda).',
  'Esta loja ainda não está a aceitar reservas.':
      'This store is not accepting reservations yet.',
  'Esta loja ainda não está a aceitar pedidos.':
      'This store is not accepting orders yet.',
  // 30/11/2026 (missão cancelar-escolha-reserva): o saldo é a 1.ª opção e diz
  // "o valor todo, já"; a 2.ª diz o meio pelo nome. Saíram as frases antigas
  // ("Carteira Bora", "Devolver para a minha conta").
  'O valor todo, já. Podes usar na mesma hora no próximo pedido.':
      'The full amount, right away. You can use it on your next order immediately.',
  'Devolver ao cartão':
      'Refund to my card',
  'Devolver ao MB Way':
      'Refund to MB Way',
  'Normalmente na hora.':
      'Usually immediately.',
  '5 a 10 dias úteis.':
      '5 to 10 business days.',
  'O valor estava só reservado no teu cartão, ainda não foi cobrado. Ao cancelar, a reserva é libertada e não pagas nada.':
      'The amount was only held on your card and has not been charged yet. If you cancel, the hold is released and you pay nothing.',
  'Pedido cancelado. A reserva no teu cartão foi libertada: não pagaste nada.':
      'Order cancelled. The hold on your card was released: you paid nothing.',
  'Reservado no cartão':
      'Held on card',
  '{0} (reservado)':
      '{0} (held)',
  'Valor reservado no teu cartão. Só é cobrado quando o pedido avançar; se cancelares antes, não pagas nada.':
      'Amount held on your card. It is only charged when the order moves forward; if you cancel before that, you pay nothing.',
  'Reembolso enviado para o teu MB Way. Normalmente chega na hora.':
      'Refund sent to your MB Way. It usually arrives immediately.',
  'Reembolso em curso. Pode demorar 5 a 10 dias úteis a aparecer no cartão.':
      'Refund in progress. It may take 5 to 10 business days to show on your card.',
  'Recebes €{0}':
      'You get €{0}',
  'Os teus tokens (€{0}) voltam como tokens, com a mesma validade.':
      'Your tokens (€{0}) come back as tokens, with the same expiry.',
  'Cancelado. Devolução por MB Way, normalmente na hora.':
      'Cancelled. Refund via MB Way, usually immediately.',
  'Cancelado. Devolução ao cartão em 5 a 10 dias úteis.':
      'Cancelled. Refund to your card in 5 to 10 business days.',
  'Tempo maior do que o normal: a loja está com muitos pedidos.':
      'Longer than usual: the store is very busy.',
  // 29/10/2026 (C7, adendo 5 item 7): "Se faltar um produto" no pagamento.
  'Se faltar um produto':
      'If a product is missing',
  'Escolhe agora. Guardamos a tua escolha para a próxima vez.':
      'Choose now. We will remember your choice for next time.',
  'Trocar por um parecido':
      'Swap it for a similar one',
  'Tirar e devolver o valor':
      'Remove it and refund the amount',
  'Falar comigo no chat':
      'Talk to me in the chat',
  'O estafeta escolhe o produto mais parecido.':
      'The courier picks the closest product.',
  'O produto sai do pedido e não pagas por ele.':
      'The product is taken off the order and you do not pay for it.',
  'O estafeta escreve-te no chat, com foto, antes de decidir.':
      'The courier messages you in the chat, with a photo, before deciding.',
  'Se faltar um produto, o cliente quer: trocar por um parecido.':
      'If a product is missing, the customer wants: swap it for a similar one.',
  'Se faltar um produto, o cliente quer: tirar do pedido (marca "não há").':
      'If a product is missing, the customer wants: take it off the order (mark "not available").',
  'Se faltar um produto, o cliente quer: falar contigo no chat, com foto.':
      'If a product is missing, the customer wants: talk to you in the chat, with a photo.',
  'Quando queres receber?':
      'When do you want it?',
  'Entregar agora':
      'Deliver now',
  'Agendar':
      'Schedule',
  'Esta loja não aceita pedidos agendados neste momento.':
      'This store is not accepting scheduled orders right now.',
  'A carregar horários…':
      'Loading times…',
  'Sem horários livres neste dia.':
      'No free times on this day.',
  'Escolhe uma hora para continuar.':
      'Choose a time to continue.',
  'Podes cancelar sem custo até 1 h antes.':
      'You can cancel free of charge up to 1 h before.',
  'Agendado para {0}, {1}':
      'Scheduled for {0}, {1}',
  'Amanhã':
      'Tomorrow',
  'Preço mais baixo dos últimos 30 dias: {0}':
      'Lowest price in the last 30 days: {0}',
  'Antes {0}':
      'Was {0}',
  'Loja fechada: agenda para quando abrir':
      'Store closed: schedule for when it opens',
  'Pedido agendado':
      'Order scheduled',
  'Chamamos o estafeta perto da hora marcada.':
      'We call the courier close to the scheduled time.',
  'A hora escolhida já não está livre. Volta ao carrinho e escolhe outra.':
      'The chosen time is no longer available. Go back to the cart and choose another one.',
  'Os pedidos agendados não estão disponíveis agora.':
      'Scheduled orders are not available right now.',
  'Não foi possível marcar a hora do pedido. Verifica a ligação e tenta de novo.':
      "We couldn't book the order time. Check your connection and try again.",
  'Promoções e novidades':
      'Offers and news',
  'Queres receber promoções e novidades das lojas da Guarda? Podes mudar quando quiseres no Perfil.':
      'Would you like to receive offers and news from shops in Guarda? You can change this anytime in your Profile.',
  'Sim':
      'Yes',
  'Já levantaste um prémio há pouco tempo. O prémio fica guardado.':
      'You claimed a prize recently. This prize stays saved.',
  'Só podes levantar um prémio a cada 30 dias. O próximo fica disponível a {0}; até lá o prémio fica guardado.':
      'You can claim one prize every 30 days. The next one is available on {0}; until then this prize stays saved.',
  'Nos dias sem prémio novo ganhas os tokens do dia. O prémio que já conquistaste fica guardado.':
      "On days without a new prize you earn that day's tokens. The prize you already won stays saved.",
  'Próximo prémio disponível a {0}.':
      'Next prize available on {0}.',
  'tokens':
      'tokens',
  // Adendo 1 m4 (08/11/2026): chat do suporte com a equipa Bora.
  'Estás a falar com a equipa Bora.':
      'You are talking to the Bora team.',
  'Abrir o WhatsApp da Bora':
      'Open Bora on WhatsApp',
  // Amigo Bora (08/11/2026, missão m4).
  'Sou o Amigo Bora. Sei o que há na Guarda e o que costumas pedir. Pergunta-me o que quiseres.':
      "I'm Amigo Bora. I know what's on in Guarda and what you usually order. Ask me anything.",
  'Ajuda-me a escolher':
      'Help me choose',
  'Amigo Bora':
      'Amigo Bora',
  'Na marcação escolhe: {0}':
      'In the booking choose: {0}',
  'Sem o total da {0}, comparei artigo a artigo. Manda o print do total para comparar a conta toda.':
      'Without the {0} total, I compared item by item. Send a screenshot of the total to compare the whole bill.',
  'Chamo-te {0}.':
      'I call you {0}.',
  'à segunda':
      'on Mondays',
  'à terça':
      'on Tuesdays',
  'à quarta':
      'on Wednesdays',
  'à quinta':
      'on Thursdays',
  'à sexta':
      'on Fridays',
  'ao sábado':
      'on Saturdays',
  'ao domingo':
      'on Sundays',
  'de manhã':
      'in the morning',
  'ao almoço':
      'at lunch',
  'à tarde':
      'in the afternoon',
  'à noite':
      'at night',
  'Costumas pedir no {0} {1} {2}.':
      'You usually order from {0} {1} {2}.',
  'Lojas favoritas: {0}.':
      'Favourite shops: {0}.',
  'Pedes muitas vezes: {0}.':
      'You often order: {0}.',
  'Disseste-me: {0}.':
      'You told me: {0}.',
  'Gostas de: {0}.':
      'You like: {0}.',
  'O que o Amigo Bora sabe de mim':
      'What Amigo Bora knows about me',
  'Esquecer tudo?':
      'Forget everything?',
  'O Amigo Bora esquece o que sabe sobre ti e só volta a aprender com o que fizeres daqui para a frente. Os teus pedidos ficam.':
      'Amigo Bora forgets what it knows about you and only learns again from what you do from now on. Your orders stay.',
  'Esquecer tudo':
      'Forget everything',
  'Pronto: esqueci tudo.':
      'Done: I forgot everything.',
  'Não consegui mudar agora. Tenta outra vez.':
      "I couldn't change it now. Try again.",
  'O que sei de ti':
      'What I know about you',
  'Ainda não sei nada de ti. Vou aprendendo com os teus pedidos e com o que me disseres.':
      "I don't know anything about you yet. I'll learn from your orders and from what you tell me.",
  'Deixar o Amigo lembrar-se de mim':
      'Let Amigo remember me',
  'Desligado, o Amigo não usa nem guarda o que sabe de ti.':
      "When off, Amigo doesn't use or keep what it knows about you.",
  // Casa & Manutenção — lançamento (09/11/2026): material e selo "Novo".
  'Novo': 'New',
  'Material': 'Materials',
  'Para pedir, confirma que já tens todo o material: o profissional leva só as ferramentas.':
      'To book, confirm you already have all the materials: the pro only brings the tools.',
  'O profissional leva só as ferramentas. O material (peças, parafusos, suportes, silicone) é teu: tem tudo em casa antes da hora marcada.':
      'The pro only brings the tools. The materials (parts, screws, brackets, silicone) are yours: have everything at home before the booked time.',
  '{0} — o profissional leva só as ferramentas':
      '{0} — the pro only brings the tools',
  'Material do cliente — levas só as ferramentas':
      "Client's materials — bring only your tools",
  // 15/11/2026 (app-15-11): convites sem o erro técnico no ecrã.
  'Não foi possível carregar. Tente outra vez.':
      'Could not load. Try again.',
  // checkup-15-11 (B3.7): pagamento e encomendas da Loja Online.
  'Pagas com MB WAY ou cartão e recebes pelo correio.':
      'Pay with MB WAY or card and get it by post.',
  'Aceita o pagamento na app MB WAY do teu telemóvel.':
      'Accept the payment in the MB WAY app on your phone.',
  'Ainda não recebemos a confirmação do pagamento. Vê em "As minhas encomendas" daqui a pouco.':
      'We have not received the payment confirmation yet. Check "My orders" in a little while.',
  'O pagamento não foi concluído. Não te foi cobrado nada.':
      'The payment was not completed. You were not charged.',
  'Encomenda feita!':
      'Order placed!',
  'Vais receber a encomenda pelo correio.':
      'You will receive your order by post.',
  'Morada de envio':
      'Shipping address',
  'Rua, número e andar':
      'Street, number and floor',
  'Como queres pagar?':
      'How do you want to pay?',
  'Esta loja envia pelo correio: não há pagamento em dinheiro.':
      'This store ships by post: no cash payment.',
  'Pagar {0}':
      'Pay {0}',
  'As minhas encomendas':
      'My orders',
  'Ainda não fizeste nenhuma encomenda.':
      'You have not placed any orders yet.',
  'Código de seguimento: {0}':
      'Tracking code: {0}',
  'Escreve o teu nome completo.':
      'Write your full name.',
  'Escreve um telemóvel português válido.':
      'Write a valid Portuguese mobile number.',
  'Escreve a morada com rua e número.':
      'Write the address with street and number.',
  'O código postal tem de ser 1234-567.':
      'The postcode must be 1234-567.',
  'Escreve a localidade.':
      'Write the town.',
  'A loja ainda não está aberta.':
      'The store is not open yet.',
  'Falta completar a morada de envio.':
      'Please complete the shipping address.',
  'Podes encomendar de 1 a 5 unidades.':
      'You can order 1 to 5 units.',
  'Não foi possível iniciar o pagamento. Tenta outra vez.':
      'Could not start the payment. Try again.',
  'Paga, a preparar':
      'Paid, being prepared',
  'A caminho do armazém':
      'On its way to the warehouse',
  'Enviada pelo correio':
      'Sent by post',
  'Entregue':
      'Delivered',
  // 16/11/2026 — ecrã de nova palavra-passe
  'Ligação já usada':
      'Link already used',
  'Esta ligação já foi usada. Se já guardou a palavra-passe, entre com ela.':
      'This link has already been used. If you already saved your password, sign in with it.',
  'Essa palavra-passe é muito comum. Escolha outra, com letras e números.':
      'That password is too common. Choose another one, with letters and numbers.',
  // Limpeza longe da Guarda (19/11/2026)
  'Taxa de deslocação': 'Travel fee',
  'Taxa de deslocação ({0} km de estrada)': 'Travel fee ({0} km by road)',
  'Ainda não fazemos limpezas tão longe da Guarda.': "We don't do cleanings that far from Guarda yet.",
  'Ainda não fazemos limpezas a mais de {0} km da Guarda.': "We don't do cleanings more than {0} km from Guarda yet.",
  'inclui {0} de deslocação': 'includes {0} travel fee',
  'Sem talões neste período.': 'No receipts in this period.',
  // Limpeza em equipa (19/11/2026)
  "+ {0} × {1}": "+ {0} × {1}",
  "A que escolheres fica na equipa; as outras vagas vão para as primeiras disponíveis.": "The one you choose joins the team; the other spots go to the first available.",
  "A tua equipa · {0} de {1} confirmadas": "Your team · {0} of {1} confirmed",
  "Cada profissional faz {0} h, todas à mesma hora.": "Each professional works {0} h, all at the same time.",
  "Casa grande ou vivenda? Com 2 profissionais fica pronto mais depressa": "Big house or villa? With 2 professionals it gets done faster",
  "Em dinheiro: entregas {0} a cada profissional.": "In cash: you give {0} to each professional.",
  "Em dinheiro: {0}.": "In cash: {0}.",
  "Equipa": "Team",
  "Mais do que uma profissional só no modo Por hora.": "More than one professional only in the Per hour mode.",
  "Quantas profissionais?": "How many professionals?",
  "Vaga {0}": "Spot {0}",
  "Vaga {0} — {1}": "Spot {0} — {1}",
  "Vaga {0} — à espera de profissional": "Spot {0} — waiting for a professional",
  "{0} profissionais": "{0} professionals",
  "{0} profissionais × {1} h": "{0} professionals × {1} h",
  "{0} × {1}": "{0} × {1}",
  "{0} ✓ · {1}": "{0} ✓ · {1}",
  // 28/11/2026 (limpeza-planos — planos de limpeza e Bora Empresas). À mão; os mesmos pares estão em
  // tool/l10n/traducoes/pt-en-44-limpeza-planos.json.
  "A cada limpeza": "Every cleaning",
  "A cada limpeza (24 h antes)": "Every cleaning (24 h before)",
  "A hora que a empresa quiser: antes de abrir, durante ou depois de fechar.": "Whatever time suits the business: before opening, during or after closing.",
  "A limpeza de {0} não se faz e não é cobrada. As outras continuam.": "The cleaning on {0} won't happen and won't be charged. The others carry on.",
  "A profissional leva (+3 €)": "The professional brings them (+3 €)",
  "A profissional que aceitar a primeira limpeza fica a tua profissional fixa.": "The professional who accepts the first cleaning becomes your regular professional.",
  "A tua profissional: {0}. Se faltar, outra vem no lugar dela.": "Your professional: {0}. If she can't come, another one comes instead.",
  "Ainda não houve cobranças.": "No charges yet.",
  "Ainda não tens um plano de limpeza.": "You don't have a cleaning plan yet.",
  "As próximas limpezas aparecem aqui logo que o plano comece.": "Your next cleanings show up here as soon as the plan starts.",
  "Ativo": "Active",
  "Bora Empresas": "Bora Business",
  "Cancelar o plano": "Cancel the plan",
  "Cancelar o plano?": "Cancel the plan?",
  "Cancelas quando quiseres, sem taxa, em Limpeza → O meu plano. Saltar uma limpeza é grátis até 24 h antes.": "Cancel whenever you like, with no fee, in Cleaning → My plan. Skipping a cleaning is free up to 24 h before.",
  "Cartão guardado.": "Card saved.",
  "Cartão {0} •••• {1} · {2}": "Card {0} •••• {1} · {2}",
  "Cartão, MB Way ou dinheiro.": "Card, MB Way or cash.",
  "Cliente de plano (limpeza fixa)": "Plan customer (regular cleaning)",
  "Cobramos 24 h antes": "We charge 24 h before",
  "Cobramos 24 h antes de cada limpeza, e só com a profissional confirmada.": "We charge 24 h before each cleaning, and only once the professional is confirmed.",
  "Cobranças": "Charges",
  "Com que frequência?": "How often?",
  "Começa: {0}": "Starts: {0}",
  "Começar plano": "Start plan",
  "Como entrar": "How to get in",
  "Como entrar (chave, código) — opcional": "How to get in (key, code) — optional",
  "Como entrar: aparece aqui no dia da limpeza.": "How to get in: shows up here on the day of the cleaning.",
  "Conta feita com {0} limpezas por mês, em média.": "Worked out with {0} cleanings a month, on average.",
  "Criar plano para a casa": "Create a plan for my home",
  "Dados da empresa": "Business details",
  "De 15 em 15 dias ou todas as semanas, desde 9,80 €/h. Só cartão, cancelas quando quiseres.": "Every 2 weeks or every week, from 9,80 €/h. Card only, cancel whenever you like.",
  "Em pausa": "Paused",
  "Email de faturação": "Billing email",
  "Escolhe a morada numa das sugestões, para sabermos onde é.": "Pick the address from one of the suggestions, so we know where it is.",
  "Escolhe entre {0} e {1} dias da semana.": "Choose between {0} and {1} days of the week.",
  "Escolhe {0} dia(s) da semana.": "Choose {0} day(s) of the week.",
  "Falta guardar o cartão para o plano começar. Não cobramos nada agora.": "Save your card so the plan can start. We don't charge anything now.",
  "Falta o email de faturação.": "The billing email is missing.",
  "Falta o nome da empresa.": "The business name is missing.",
  "Hora: {0}": "Time: {0}",
  "Horas mudadas. O preço por hora é o mesmo.": "Hours changed. The price per hour stays the same.",
  "Horas por limpeza": "Hours per cleaning",
  "Horas por visita (mínimo 1 h)": "Hours per visit (minimum 1 h)",
  "Horário mudado.": "Schedule changed.",
  "Juntar cartão": "Add card",
  "Leva os produtos (estão incluídos).": "Bring the products (they're included).",
  "Limpeza para empresas": "Cleaning for businesses",
  "Limpeza saltada.": "Cleaning skipped.",
  "Lojas, escritórios, clínicas, cafés. À hora que quiseres, desde 12 €/h, produtos incluídos.": "Shops, offices, clinics, cafés. At the time you want, from 12 €/h, products included.",
  "Manter o plano": "Keep the plan",
  "Mudar dia e hora": "Change day and time",
  "Mudar dia/hora": "Change day/time",
  "Mudar horas": "Change hours",
  "Mês": "Month",
  "No início de cada mês cobramos as limpezas desse mês já confirmadas. Até lá, cobramos cada limpeza 24 h antes.": "At the start of each month we charge that month's cleanings that are already confirmed. Until then, we charge each cleaning 24 h before.",
  "Nome da empresa": "Business name",
  "Não foi possível abrir o cartão.": "Couldn't open the card form.",
  "Não foi possível concluir.": "Couldn't finish this.",
  "Não foi possível criar o plano.": "Couldn't create the plan.",
  "Não há pagamento por confirmar.": "There's no payment to confirm.",
  "O NIF tem de ter 9 algarismos.": "The tax number (NIF) must have 9 digits.",
  "O cartão não foi guardado.": "The card wasn't saved.",
  "O meu plano": "My plan",
  "O mês de uma vez": "The whole month at once",
  "O pagamento não ficou confirmado. Podes trocar o cartão.": "The payment wasn't confirmed. You can change your card.",
  "O plano acaba hoje. As limpezas já pagas que ainda não foram feitas voltam para a tua carteira. Não há taxa. Se a limpeza das próximas 24 h já tiver profissional confirmada, essa mantém-se.": "The plan ends today. Cleanings already paid for that haven't happened yet go back to your wallet. There's no fee. If the cleaning in the next 24 h already has a confirmed professional, that one stays.",
  "O plano ficou guardado sem cartão e sem cobrança. Junta o cartão em \"O meu plano\".": "The plan was saved with no card and no charge. Add your card in \"My plan\".",
  "O preço por hora é o mesmo; cada uma recebe a sua parte.": "The price per hour is the same; each one gets her share.",
  "O que precisa?": "What does it need?",
  "O teu banco pede para confirmares um pagamento.": "Your bank is asking you to confirm a payment.",
  "Onde é a casa?": "Where is the home?",
  "Onde é a empresa?": "Where is the business?",
  "Os planos com cartão fazem-se na app do telemóvel.": "Card plans are set up in the phone app.",
  "Os produtos estão incluídos: a profissional leva-os.": "Products are included: the professional brings them.",
  "Pagamento confirmado.": "Payment confirmed.",
  "Pagamento: cartão (os planos são só com cartão). A seguir escolhes ou juntas o cartão — não cobramos nada agora.": "Payment: card (plans are card only). Next you pick or add your card — we don't charge anything now.",
  "Plano (mais barato)": "Plan (cheaper)",
  "Plano cancelado.": "Plan cancelled.",
  "Plano de limpeza": "Cleaning plan",
  "Popular": "Popular",
  "Preço por hora": "Price per hour",
  "Produtos incluídos.": "Products included.",
  "Produtos levados pela profissional: {0}": "Products brought by the professional: {0}",
  "Profissional confirmada": "Professional confirmed",
  "Próximas limpezas": "Next cleanings",
  "Que dia da semana?": "Which day of the week?",
  "Que dias da semana?": "Which days of the week?",
  "Que espaço é?": "What kind of space is it?",
  "Que tamanho tem a casa?": "How big is the home?",
  "Saltar esta limpeza?": "Skip this cleaning?",
  "Sem cartão guardado.": "No card saved.",
  "Sem preço — verifica a ligação.": "No price — check your connection.",
  "Sugerimos {0} h para esta casa. Podes mudar.": "We suggest {0} h for this home. You can change it.",
  "Só a profissional vê, e só no dia da limpeza.": "Only the professional sees it, and only on the day of the cleaning.",
  "Tarefas": "Tasks",
  "Taxa de deslocação: {0}": "Travel fee: {0}",
  "Tenho em casa": "I have them at home",
  "Trocar cartão": "Change card",
  "Um pagamento não passou. Troca o cartão para não perderes a limpeza.": "A payment didn't go through. Change your card so you don't lose the cleaning.",
  "Uma vez": "One-off",
  "Vale a partir da próxima limpeza (as das próximas 24 h ficam como estão).": "Applies from the next cleaning (the ones in the next 24 h stay as they are).",
  "Vêm 2 profissionais e acabam em metade do tempo": "2 professionals come and finish in half the time",
  "profissionais": "professionals",
  "{0} por limpeza": "{0} per cleaning",
  "{0} por limpeza · {1}": "{0} per cleaning · {1}",
  "{0} × {1} h{2}": "{0} × {1} h{2}",
  "À espera do cartão": "Waiting for the card",
  "Área aproximada (m²)": "Approximate area (m²)",
  "≈ {0} por mês": "≈ {0} per month",
  "≈ {0} por mês · pago este mês: {1}": "≈ {0} per month · paid this month: {1}",
  // 28/11/2026 — passo "Falta só isto" (telemóvel de qualquer país + morada exata).
  "Falta só isto": "Just one more thing",
  "Para o estafeta te encontrar e falar contigo.":
      "So the courier can find you and talk to you.",
  "O teu telemóvel": "Your mobile number",
  "A tua morada exata": "Your exact address",
  "Rua e número da porta": "Street and door number",
  "Andar e porta (opcional)": "Floor and flat (optional)",
  "Indicações para o estafeta (opcional)": "Directions for the courier (optional)",
  "Portão verde, tocar à campainha 3": "Green gate, ring bell 3",
  "Confirma onde é a tua porta": "Confirm where your door is",
  "Arrasta o pino ou toca no mapa até ficar em cima da tua porta.":
      "Drag the pin or tap the map until it is right on your door.",
  "Escreve a rua e o número da porta.": "Write the street and the door number.",
  "Falta o número da porta (ex.: Rua do Comércio, 12).":
      "The door number is missing (e.g.: Rua do Comércio, 12).",
  "Número inválido para o país escolhido. Confirma o indicativo e o número.":
      "Invalid number for the chosen country. Check the country code and the number.",
  "O estafeta usa este número para te contactar (chamada ou WhatsApp) se precisar.":
      "The courier uses this number to contact you (call or WhatsApp) if needed.",
  "Indicativo do país": "Country code",
  "Falta o teu telemóvel: o estafeta precisa dele para te contactar. Põe-no e tenta de novo.":
      "Your mobile number is missing: the courier needs it to contact you. Add it and try again.",
  "Falta a morada exata da entrega (rua e número da porta). Põe-na e tenta de novo.":
      "The exact delivery address is missing (street and door number). Add it and try again.",
  "Falta dizer onde está o carro (rua e número).":
      "Tell us where the car is (street and number).",
  // 28/11/2026 (prémios do check-in na marcação normal). À mão; os mesmos pares estão em
  // tool/l10n/traducoes/pt-en-46-premios-marcacao.json.
  "A pagar": "To pay",
  "Com o prémio sobra tão pouco que só dá para pagar em dinheiro.": "With the reward, so little is left that it can only be paid in cash.",
  "Guardas o prémio para outra vez.": "You keep the reward for another time.",
  "Não pagas nada: o prémio cobre esta lavagem.": "You pay nothing: the reward covers this wash.",
  "Não pagas nada: o prémio cobre esta limpeza.": "You pay nothing: the reward covers this cleaning.",
  "O prémio paga a lavagem por fora. Pagas a diferença.": "The reward pays for the outside wash. You pay the difference.",
  "O prémio paga {0} h de limpeza Standard. Pagas a diferença.": "The reward pays for {0} h of Standard cleaning. You pay the difference.",
  "O teu prémio já não está disponível. Confirma outra vez sem o prémio.": "Your reward is no longer available. Confirm again without the reward.",
  "O teu prémio já não está disponível. Pede outra vez sem o prémio.": "Your reward is no longer available. Order again without the reward.",
  "Prémio do check-in": "Check-in reward",
  "Tens uma lavagem por fora grátis (prémio do check-in)": "You have a free outside car wash (check-in reward)",
  "Tens {0} h de limpeza grátis (prémio do check-in)": "You have {0} h of free cleaning (check-in reward)",
  "Usar o meu prémio: menos {0}.": "Use my reward: {0} off.",
  // 28/11/2026 (limpeza-ecras-didaticos — escolha em cartões e plano em passos). À mão; os mesmos pares
  // estão em tool/l10n/traducoes/pt-en-45-limpeza-passos.json.
  "A mesma profissional. Pagas no cartão e cancelas quando quiseres.": "The same professional. You pay by card and cancel whenever you like.",
  "A profissional leva os produtos": "The professional brings the products",
  "A que horas?": "What time?",
  "A que quiseres: antes de abrir, durante ou depois de fechar.": "Whenever you like: before opening, during or after closing.",
  "Acabam em metade do tempo. O preço por hora é o mesmo.": "They finish in half the time. The price per hour is the same.",
  "Agora não pagas nada. Cancelas quando quiseres, sem taxa.": "You don't pay anything now. Cancel whenever you like, with no fee.",
  "Chave, código da porta… Só a profissional vê, e só no dia.": "Key, door code… Only the professional sees it, and only on the day.",
  "Começa a {0}": "Starts on {0}",
  "Como entrar (opcional)": "How to get in (optional)",
  "Como se entra?": "How do we get in?",
  "Como é a tua casa?": "What is your home like?",
  "Dados para a fatura": "Invoice details",
  "Escolhe {0} dias.": "Choose {0} days.",
  "Escolhe {0} ou mais dias.": "Choose {0} or more days.",
  "Escolhes o dia. Pagas com cartão, MB Way ou dinheiro.": "You choose the day. Pay by card, MB Way or cash.",
  "Está tudo certo?": "Is everything right?",
  "Horas por visita": "Hours per visit",
  "Inclui {0} de deslocação": "Includes {0} travel fee",
  "Lojas, escritórios, cafés. À hora que quiseres, com produtos incluídos.": "Shops, offices, cafés. At the time you want, with products included.",
  "Mais uma hora": "One more hour",
  "Menos uma hora": "One hour less",
  "No mínimo 1 h.": "At least 1 h.",
  "Pagas no cartão na véspera de cada limpeza, só quando a profissional está confirmada.": "You pay by card the day before each cleaning, only once the professional is confirmed.",
  "Pagas no cartão no início de cada mês, só as limpezas com profissional confirmada.": "You pay by card at the start of each month, only for cleanings with a confirmed professional.",
  "Para a minha loja ou empresa": "For my shop or business",
  "Passo {0} de {1}": "Step {0} of {1}",
  "Poupas {0} por limpeza": "You save {0} per cleaning",
  "Prefiro pagar o mês de uma vez": "I'd rather pay the whole month at once",
  "Produtos incluídos": "Products included",
  "Quando começa?": "When does it start?",
  "Quanto mais vezes, mais barato fica cada hora.": "The more often, the cheaper each hour.",
  "Que limpeza queres?": "Which cleaning do you want?",
  "Só uma vez": "Just once",
  "Tamanho": "Size",
  "Toca em tudo o que queres. Os produtos estão incluídos.": "Tap everything you want. Products are included.",
  "Todas as semanas, mais barato": "Every week, cheaper",
  "Vêm 2 profissionais": "2 professionals come",
  "cerca de {0} limpezas por mês": "about {0} cleanings a month",
  "desde 12 €/h": "from 12 €/h",
  "desde 9,80 €/h": "from 9,80 €/h",
  "{0} h por limpeza": "{0} h per cleaning",
  "{0} h · {1} profissionais": "{0} h · {1} professionals",
  // limpeza-extras-2026-11-30 (fotos, extras, garantia, mais tempo)
  "+{0} h · {1}": "+{0} h · {1}",
  "A profissional aceita primeiro. Só pagas depois de ela aceitar.": "The professional accepts first. You only pay after she accepts.",
  "A profissional aceitou! Paga {0} por MB Way.": "The professional accepted! Pay {0} with MB Way.",
  "A profissional aceitou. A cobrar {0} no cartão…": "The professional accepted. Charging {0} to your card…",
  "A profissional não pode ficar mais tempo hoje. Não pagaste nada.": "The professional can't stay longer today. You paid nothing.",
  "A profissional tem outra limpeza a seguir. Não dá para ficar mais tempo.": "The professional has another cleaning next. She can't stay longer.",
  "Aprova o pagamento na app MB Way. Tens {0} minutos.": "Approve the payment in the MB Way app. You have {0} minutes.",
  "As fotos «antes» tiram-se antes de começar.": "\"Before\" photos are taken before starting.",
  "As fotos «depois» tiram-se com a limpeza em curso.": "\"After\" photos are taken while the cleaning is in progress.",
  "Cartão •••• {0}": "Card •••• {0}",
  "Combinado. Pagas {0} em dinheiro à profissional.": "Agreed. You pay {0} in cash to the professional.",
  "Como pagas": "How you pay",
  "Contam como tempo a mais, ao mesmo preço por hora.": "They count as extra time, at the same hourly price.",
  "Escolhe outra hora para a visita.": "Choose another time for the visit.",
  "Escreve o número do MB Way.": "Enter your MB Way number.",
  "Ex.: a casa de banho ficou com manchas": "E.g.: the bathroom was left with stains",
  "Extras (+{0} min)": "Extras (+{0} min)",
  "Extras (opcional)": "Extras (optional)",
  "Extras: +{0} · +{1} (somados ao total)": "Extras: +{0} · +{1} (added to the total)",
  "Faltam as fotos antes e depois para concluir.": "The before and after photos are missing to finish.",
  "Garantia cancelada.": "Guarantee cancelled.",
  "Garantia feita.": "Guarantee visit done.",
  "Garantia marcada. Voltamos sem custo.": "Guarantee booked. We come back at no cost.",
  "Garantia pedida. Estamos a confirmar a profissional.": "Guarantee requested. We are confirming the professional.",
  "Garantia pedida. Voltamos sem custo.": "Guarantee requested. We come back at no cost.",
  "Já aprovei": "I've approved",
  "Já chegaste ao máximo de horas a mais nesta limpeza.": "You've reached the maximum extra hours for this cleaning.",
  "Já há um pedido de tempo extra à espera.": "There is already an extra time request waiting.",
  "Já tens o máximo de fotos deste tipo.": "You already have the maximum photos of this type.",
  "Não ficou bem?": "Not quite right?",
  "Não ficou bem? Voltamos em 48 h sem custo": "Not quite right? We come back within 48 h at no cost",
  "Não tens cartão guardado. Escolhe MB Way ou dinheiro.": "You have no saved card. Choose MB Way or cash.",
  "Número do MB Way": "MB Way number",
  "O pagamento do tempo extra não passou. A limpeza acaba à hora marcada.": "The extra time payment didn't go through. The cleaning ends at the scheduled time.",
  "O prazo da garantia já passou.": "The guarantee period has ended.",
  "Os extras só se juntam antes de pagar.": "Extras can only be added before paying.",
  "Pedir a garantia": "Request the guarantee",
  "Pedir à profissional": "Ask the professional",
  "Pediste mais {0} h. À espera que a profissional aceite ({1}). Ainda não pagas nada.": "You asked for {0} more h. Waiting for the professional to accept ({1}). You don't pay anything yet.",
  "Podes pedir até {0}.": "You can request it until {0}.",
  "Precisa de mais tempo?": "Need more time?",
  "Só dá para pedir com a limpeza em curso.": "You can only ask while the cleaning is in progress.",
  "Tempo extra (+{0} min)": "Extra time (+{0} min)",
  "Tempo extra confirmado: +{0} h.": "Extra time confirmed: +{0} h.",
  "Total: {0} ({1} por hora)": "Total: {0} ({1} per hour)",
  "Voltamos sem custo para corrigir. Diz-nos o que ficou mal.": "We come back at no cost to fix it. Tell us what wasn't right.",
  "{0} · +{1} · +{2}": "{0} · +{1} · +{2}",
  // jyosmi-parceiro-2026-12-02: painel do parceiro em inglês + reserva grátis com mesas.
  // Fonte: tool/l10n/traducoes/pt-en-47-parceiro-2026-12-02.json (juntar à mão, não regenerar).
  "\"{0}\" e os seus {1} itens serão removidos.": "\"{0}\" and its {1} items will be removed.",
  "+ Criar nova categoria": "+ Create new category",
  "+{0} gorjeta": "+{0} tip",
  "+{0} min": "+{0} min",
  "A Bora deve-te {0} (settlement semanal).": "Bora owes you {0} (weekly settlement).",
  "A Bora fecha a semana todas as segundas e transfere após o fecho.": "Bora closes the week every Monday and transfers after closing.",
  "A Bora vai pagar-te": "Bora will pay you",
  "A IA ainda não está configurada.": "AI is not set up yet.",
  "A IA não respondeu. Tenta outra vez daqui a pouco.": "The AI didn't respond. Try again in a moment.",
  "A IA não tem nada para sugerir.": "The AI has nothing to suggest.",
  "A chamar estafeta...": "Calling courier...",
  "A chamar...": "Calling...",
  "A confirmar...": "Confirming...",
  "A diferença volta ao cartão do cliente.": "The difference goes back to the customer's card.",
  "A diferença volta à carteira Bora do cliente.": "The difference goes back to the customer's Bora wallet.",
  "A entregar à Bora": "To hand over to Bora",
  "A entregar à Bora: {0}": "To hand over to Bora: {0}",
  "A enviar imagem...": "Uploading image...",
  "A guardar...": "Saving...",
  "A guardar…": "Saving…",
  "A lei obriga a Bora a comunicar às Finanças os dados de quem trabalha pela plataforma. {0}": "The law requires Bora to report to the tax authority the details of everyone who works through the platform. {0}",
  "A loja está fechada a essa hora. Nesse dia abre {0}.": "The store is closed at that time. On that day it opens {0}.",
  "A loja não tem nenhum dia aberto nos próximos {0} dias.": "The store has no open days in the next {0} days.",
  "A loja pode abrir ao público.": "The store can open to the public.",
  "A marcar...": "Booking...",
  "A mesa fica guardada para si enquanto o restaurante responde.": "The table is held for you while the restaurant responds.",
  "A mesa fica livre para outra pessoa.": "The table becomes free for someone else.",
  "A minha conta": "My account",
  "A preparar o preço para o cliente…": "Preparing the price for the customer…",
  "A que horas chega?": "What time does it arrive?",
  "A receber da Bora: {0}": "To receive from Bora: {0}",
  "A receber no acerto semanal": "To receive in the weekly settlement",
  "A receber normalmente": "To receive as usual",
  "A sugestão por IA está desligada.": "AI suggestion is turned off.",
  "A tua candidatura foi rejeitada. Fala connosco se tiveres dúvidas.": "Your application was rejected. Contact us if you have questions.",
  "A tua conta foi removida. Fala connosco se precisares.": "Your account was removed. Contact us if you need help.",
  "A tua conta foi suspensa. Fala connosco se tiveres dúvidas.": "Your account was suspended. Contact us if you have questions.",
  "A tua conta não está ativa": "Your account is not active",
  "A tua conta não está ativa. Fala connosco se tiveres dúvidas.": "Your account is not active. Contact us if you have questions.",
  "A tua farmácia": "Your pharmacy",
  "A tua loja": "Your store",
  "A tua loja foi desligada pela equipa Bora e não aparece aos clientes. Fala connosco para saberes o motivo.": "Your store was turned off by the Bora team and is not shown to customers. Contact us to find out why.",
  "A verificar...": "Checking...",
  "Aberta": "Open",
  "Abertura": "Opening",
  "Abrir a loja agora": "Open the store now",
  "Aceder como parceiro": "Sign in as a partner",
  "Aceitar com ETA": "Accept with ETA",
  "Aceitar os termos de utilização": "Accept the terms of use",
  "Aceitar pedido": "Accept order",
  "Aceitar pedido — fica pronto em quanto tempo?": "Accept order — how long until it's ready?",
  "Aceitar pedido — tempo de preparação": "Accept order — preparation time",
  "Aceitar pedidos para levantamento (Takeaway)": "Accept pickup orders (Takeaway)",
  "Aceitar reservas de mesa": "Accept table reservations",
  "Aceitar — um produto só chega mais tarde": "Accept — one product arrives later",
  "Aceite{0}": "Accepted{0}",
  "Aceito": "Accepted",
  "Acerto": "Settlement",
  "Acrescentar ao pedido": "Add to order",
  "Acrescentar produto": "Add product",
  "Adiciona grupos como \"Escolha os Acompanhamentos\" ou \"Extras\".": "Add groups like \"Choose your Sides\" or \"Extras\".",
  "Adiciona pelo menos um item.": "Add at least one item.",
  "Adicionar dia": "Add day",
  "Adicionar grupo": "Add group",
  "Adicionar item": "Add item",
  "Adicionar mesa": "Add table",
  "Adicionar pausa": "Add break",
  "Adicionar produto": "Add product",
  "Agenda de Marcações": "Bookings schedule",
  "Ainda há poucos comentários para fazer um resumo.": "There are too few comments to make a summary yet.",
  "Ainda não configurado": "Not set up yet",
  "Ainda não está confirmada: o restaurante vai responder e recebe a confirmação aqui na app.": "Not confirmed yet: the restaurant will respond and you'll get the confirmation here in the app.",
  "Ainda não existem produtos registados": "No products registered yet",
  "Ainda não há acertos fechados.": "No closed settlements yet.",
  "Ainda não há nenhum prato nesta situação.": "There are no dishes in this status yet.",
  "Ainda não há pedidos entregues neste período.": "No delivered orders in this period yet.",
  "Ainda não há produtos disponíveis. Adiciona produtos em \"Gerir produtos\" para criar pedidos.": "No products available yet. Add products in \"Manage products\" to create orders.",
  "Ainda não há resumo. Carrega no botão para o criar.": "No summary yet. Tap the button to create one.",
  "Ainda sem trabalhos esta semana.": "No jobs yet this week.",
  "Almoço": "Lunch",
  "Alterar": "Change",
  "Anular": "Cancel",
  "Anular a hora marcada?": "Cancel the scheduled time?",
  "Apagar grupo?": "Delete group?",
  "Apagar {0}?": "Delete {0}?",
  "Aparece em grande no topo da tua loja na app, como o hambúrguer do mês.": "Shown prominently at the top of your store in the app, like the burger of the month.",
  "Apenas levantamento ao balcão.": "Counter pickup only.",
  "Aprovadas": "Approved",
  "As suas condições": "Your terms",
  "Atualizar resumo": "Update summary",
  "Até fechar hoje": "Until closing today",
  "Até quando": "Until when",
  "Avisar o cliente": "Notify the customer",
  "Ações rápidas": "Quick actions",
  "Balcão": "Counter",
  "Bloqueado — faltam dados": "Blocked — missing details",
  "Bloqueados": "Blocked",
  "Bloquear": "Block",
  "Bora App · extrato gerado na app": "Bora App · statement generated in the app",
  "Bora — Extrato de {0} de {1}": "Bora — Statement for {0} {1}",
  "CURBSIDE — cliente espera no carro": "CURBSIDE — customer waits in the car",
  "Capacidade": "Capacity",
  "Categoria do produto": "Product category",
  "Categoria: {0}": "Category: {0}",
  "Chamamos o estafeta a tempo de chegar quando estiver pronto.": "We call the courier in time to arrive when it's ready.",
  "Chamar estafeta": "Call courier",
  "Chamar estafeta já": "Call courier now",
  "Chamar estafeta por aqui ainda não está disponível. A Bora avisa-te quando abrir.": "Calling a courier from here isn't available yet. Bora will let you know when it opens.",
  "Chat cliente": "Customer chat",
  "Chat estafeta": "Courier chat",
  "Chega às {0}": "Arrives at {0}",
  "Chegada marcada": "Arrival scheduled",
  "Cliente BORA": "BORA customer",
  "Cliente ainda não usou no restaurante": "Customer hasn't used it at the restaurant yet",
  "Cliente apareceu — Confirmar levantamento": "Customer arrived — Confirm pickup",
  "Cliente avisado. O pedido fica guardado até às {0} enquanto ele não responde.": "Customer notified. The order is held until {0} while they don't respond.",
  "Cliente notificado": "Customer notified",
  "Cliente notificado — código de levantamento: {0}": "Customer notified — pickup code: {0}",
  "Cliente pediu ao balcão ou por telefone? Chama um estafeta para lhe levar a encomenda.": "Customer ordered at the counter or by phone? Call a courier to deliver the order.",
  "Cliente pode informar matrícula e esperar no carro.": "Customer can give their license plate and wait in the car.",
  "Cliente preferencial": "Preferred customer",
  "Cliente vai levantar": "Customer will pick up",
  "Clientes": "Customers",
  "Colar URL da imagem": "Paste image URL",
  "Combinado: fica pronto às {0}. O estafeta é chamado a tempo.": "Agreed: ready at {0}. The courier is called in time.",
  "Combinado: {0}. O cliente foi avisado e o estafeta é chamado a tempo.": "Agreed: {0}. The customer was notified and the courier is called in time.",
  "Comece por adicionar o primeiro produto para {0}.": "Start by adding the first product for {0}.",
  "Comissão Bora": "Bora commission",
  "Comissão Bora\n{0}": "Bora commission\n{0}",
  "Comissão Bora (10%)": "Bora commission (10%)",
  "Comissão Bora: {0} sobre {1} de vendas · fica para ti {2}": "Bora commission: {0} on {1} in sales · you keep {2}",
  "Comissão de {0} sobre as vendas desde {1}. {2}": "Commission of {0} on sales since {1}. {2}",
  "Completar os dados fiscais": "Complete tax details",
  "Configura primeiro a planta da sala.": "Set up the floor plan first.",
  "Configura uma vez e recebe as tuas vendas diretamente na tua conta.": "Set up once and receive your sales directly in your account.",
  "Configurar mesas e zonas": "Set up tables and zones",
  "Configurações": "Settings",
  "Consumidor final": "End consumer",
  "Conta bancária": "Bank account",
  "Conta o teu lado": "Tell your side",
  "Contas com a Bora": "Accounts with Bora",
  "Continuar +10 min": "Continue +10 min",
  "Copiar NIF": "Copy NIF",
  "Copiar Seg para dias úteis": "Copy Mon to weekdays",
  "Cria o primeiro plano para começar a configurar mesas.": "Create the first plan to start setting up tables.",
  "Criar": "Create",
  "Criar plano padrão": "Create default plan",
  "Criar resumo": "Create summary",
  "Créditos pendentes": "Pending credits",
  "Créditos usados ({0})": "Credits used ({0})",
  "Código: {0}": "Code: {0}",
  "Dados adicionais pedidos na verificação": "Additional details requested during verification",
  "Dados do negócio": "Business details",
  "Dados fiscais": "Tax details",
  "Dados fiscais completos": "Tax details complete",
  "Dados fiscais guardados.": "Tax details saved.",
  "Dados para as Finanças": "Details for the tax authority",
  "Daqui a {0} h": "In {0} h",
  "Data da decisão": "Decision date",
  "Data de nascimento": "Date of birth",
  "De: {0}": "From: {0}",
  "Decidido por": "Decided by",
  "Define as horas de abertura e fecho. Os clientes só conseguem fazer pedidos dentro destas janelas.": "Set the opening and closing hours. Customers can only place orders within these windows.",
  "Define quanto tempo a mesa fica ocupada por tamanho de grupo.": "Set how long a table is occupied by party size.",
  "Descarregar extrato (PDF)": "Download statement (PDF)",
  "Descreva o produto": "Describe the product",
  "Descrição": "Description",
  "Desligado — reservas ocultas aos clientes. (BR §14.10)": "Off — reservations hidden from customers. (BR §14.10)",
  "Desligado — só entrega. (BR §14.9)": "Off — delivery only. (BR §14.9)",
  "Desligar": "Turn off",
  "Destaque guardado.": "Highlight saved.",
  "Destaque tirado.": "Highlight removed.",
  "Detalhes indisponíveis.": "Details unavailable.",
  "Dia": "Day",
  "Dia da semana": "Day of the week",
  "Dia em que a loja está fechada": "Day the store is closed",
  "Dias fechados (feriados, férias)": "Closed days (holidays, vacations)",
  "Dinheiro em mão": "Cash in hand",
  "Disponíveis": "Available",
  "Disponível": "Available",
  "Disponível para venda": "Available for sale",
  "Distribuição": "Distribution",
  "Documento de identificação (frente e verso)": "ID document (front and back)",
  "Editar grupo": "Edit group",
  "Editar mesa": "Edit table",
  "Editar produto": "Edit product",
  "Editar {0}": "Edit {0}",
  "Eliminar mesa?": "Delete table?",
  "Em minutos (3-60). Aparece pré-seleccionado ao aceitar.": "In minutes (3-60). Appears preselected when accepting.",
  "Em trânsito": "In transit",
  "Em verificação": "Under review",
  "Email da Bora": "Bora email",
  "Entrar no painel na mesma": "Go to the dashboard anyway",
  "Entre ou crie conta para reservar.": "Sign in or create an account to reserve.",
  "Entre {0} e {1}": "Between {0} and {1}",
  "Entrega (depende da distância)": "Delivery (depends on distance)",
  "Entregue ✓": "Delivered ✓",
  "Enviado. À espera que o cliente aceite.": "Sent. Waiting for the customer to accept.",
  "Enviar ao cliente": "Send to customer",
  "Enviar o comprovativo de atividade": "Send proof of activity",
  "Enviar pedido": "Send order",
  "Erro a carregar opções: {0}": "Error loading options: {0}",
  "Escolha a hora.": "Choose the time.",
  "Escolha um dia nos próximos 60 dias.": "Choose a day within the next 60 days.",
  "Escolha uma hora dentro do turno.": "Choose a time within the shift.",
  "Escolha uma mesa.": "Choose a table.",
  "Escolhe a categoria": "Choose the category",
  "Escolhe o que falta": "Choose what's missing",
  "Escolhe os produtos para esta entrega": "Choose the products for this delivery",
  "Escolhe pelo menos um produto para chamar um estafeta.": "Choose at least one product to call a courier.",
  "Escolhe pelo menos um produto para criar o pedido.": "Choose at least one product to create the order.",
  "Escolhe quantas unidades saem de cada linha.": "Choose how many units go out from each line.",
  "Escolhe um produto": "Choose a product",
  "Escolhe uma hora daqui a mais de {0} minutos.": "Choose a time more than {0} minutes from now.",
  "Escolhe uma hora que seja daqui a menos de 4 horas.": "Choose a time less than 4 hours from now.",
  "Escolhe uma mesa.": "Choose a table.",
  "Escolhe uma sugestão para confirmar a morada.": "Choose a suggestion to confirm the address.",
  "Escolher mesa para {0} {1}": "Choose a table for {0} {1}",
  "Esconder pedidos": "Hide orders",
  "Esconder semanas anteriores": "Hide previous weeks",
  "Escreva o seu nome.": "Enter your name.",
  "Escreva o seu número de telemóvel.": "Enter your phone number.",
  "Escreve o nome do produto": "Enter the product name",
  "Escreve o preço de balcão para veres o que o cliente paga.": "Enter the counter price to see what the customer pays.",
  "Escreve o preço do quilo para veres as porções.": "Enter the price per kilo to see the portions.",
  "Escreves o preço do quilo; o cliente escolhe 200 g, 300 g, 400 g, meio quilo ou 1 kg.": "You enter the price per kilo; the customer chooses 200 g, 300 g, 400 g, half a kilo or 1 kg.",
  "Esgotado": "Sold out",
  "Esgotado até eu voltar a ligar": "Sold out until I turn it back on",
  "Esgotado só hoje": "Sold out today only",
  "Esplanada": "Terrace",
  "Essa mesa acabou de ser reservada. Escolha outra.": "That table was just reserved. Choose another.",
  "Esta ação não pode ser desfeita.": "This action cannot be undone.",
  "Esta decisão foi tomada por uma pessoa da equipa Bora, não pela app. Se não concordares, pede revisão: uma pessoa revê o teu caso e responde por escrito, com os motivos, em 7 dias.": "This decision was made by a person on the Bora team, not by the app. If you disagree, request a review: a person will review your case and reply in writing, with the reasons, within 7 days.",
  "Esta loja não pode chamar estafetas. Fala com a Bora.": "This store can't call couriers. Contact Bora.",
  "Esta promoção já terminou.": "This promotion has ended.",
  "Esta semana (previsão, fecha na segunda-feira)": "This week (forecast, closes on Monday)",
  "Esta semana: {0} pedidos · {1} em vendas": "This week: {0} orders · {1} in sales",
  "Esta semana: — ({0})": "This week: — ({0})",
  "Estafeta a caminho": "Courier on the way",
  "Estafeta chamado": "Courier called",
  "Estatísticas": "Statistics",
  "Este mês": "This month",
  "Este restaurante ainda não aceita reservas pela app.": "This restaurant doesn't accept reservations through the app yet.",
  "Etiquetas do menu": "Menu labels",
  "Ex.: Pizzas, Sobremesas, Bebidas...": "E.g. Pizzas, Desserts, Drinks...",
  "Ex.: aniversário, cadeira de bebé, alergias": "E.g. birthday, baby chair, allergies",
  "Ex: 12, A1, T-3": "E.g. 12, A1, T-3",
  "Ex: Esplanada de Verão": "E.g. Summer Terrace",
  "Exception: ": "Exception: ",
  "Exportar PDF": "Export PDF",
  "Extrato Bora": "Bora statement",
  "Extrato do mês": "Monthly statement",
  "Falar com uma pessoa da equipa Bora": "Talk to someone on the Bora team",
  "Faltam dados para as Finanças: {0}.": "Missing details for the tax authority: {0}.",
  "Fatura ao cliente: {0} (preço de balcão)": "Invoice to customer: {0} (counter price)",
  "Fechada": "Closed",
  "Fechamento": "Closing",
  "Fechar a loja agora": "Close the store now",
  "Fechar a loja agora?": "Close the store now?",
  "Fecho": "Closing",
  "Fecho semanal": "Weekly settlement",
  "Feito. O cliente foi avisado e recebe a diferença.": "Done. The customer has been notified and gets the difference.",
  "Feito. O cliente foi avisado.": "Done. The customer has been notified.",
  "Fica para ti (já sem a parte da Bora) — números do servidor": "Yours to keep (after Bora's share) — figures from the server",
  "Fica pronto a que horas?": "What time will it be ready?",
  "Fica pronto em que dia?": "What day will it be ready?",
  "Fica pronto às…": "Ready at…",
  "Ficas com": "You keep",
  "Fim da pausa": "Pause ends",
  "Fim: sem fim": "End: no end",
  "Fim: {0}": "End: {0}",
  "Forma": "Shape",
  "Foto do produto": "Product photo",
  "Futuras": "Upcoming",
  "Ganhos hoje": "Earnings today",
  "Ganhos semana": "Earnings this week",
  "Ganhos totais": "Total earnings",
  "Gerir a Minha Loja": "Manage my store",
  "Gerir opções": "Manage options",
  "Gestão de reservas, mesas e clientes.": "Manage reservations, tables and customers.",
  "Grupo grande: este pedido não prende nenhuma mesa. O restaurante organiza as mesas e confirma.": "Large group: this request doesn't hold any table. The restaurant arranges the tables and confirms.",
  "Guarda com um início para a promoção começar.": "Save with a start date so the promotion begins.",
  "Guardar alterações": "Save changes",
  "Guardar dados fiscais": "Save tax details",
  "Guardar grupo": "Save group",
  "Guardar notas": "Save notes",
  "Guardar produto": "Save product",
  "Guardar promoção": "Save promotion",
  "Histórico ({0})": "History ({0})",
  "Hoje · {0}:{1}": "Today · {0}:{1}",
  "Hora mais movimentada: {0}:00 — {1} pedido{2}": "Busiest hour: {0}:00 — {1} order{2}",
  "Hora retirada.": "Time removed.",
  "Horário de cada dia (domingo incluído)": "Hours for each day (Sunday included)",
  "Horário de pico": "Peak hours",
  "Horários de funcionamento": "Opening hours",
  "Horários guardados.": "Hours saved.",
  "Há uma proposta à espera do cliente.": "A proposal is waiting for the customer.",
  "Há {0} dias": "{0} days ago",
  "Há {0} {1}": "{0} {1} ago",
  "IBAN da tua conta bancária": "IBAN of your bank account",
  "Identificação (opcional)": "Identification (optional)",
  "Indica a categoria do produto.": "Enter the product category.",
  "Indica a morada de entrega.": "Enter the delivery address.",
  "Indica o nome do cliente": "Enter the customer's name",
  "Indica o nome do grupo.": "Enter the group name.",
  "Indica o preço": "Enter the price",
  "Indica o preço por quilo": "Enter the price per kilo",
  "Indica o preço por quilo.": "Enter the price per kilo.",
  "Indica o telefone do cliente": "Enter the customer's phone number",
  "Indique o email do parceiro.": "Enter the partner's email.",
  "Indisponíveis": "Unavailable",
  "Interior": "Indoor",
  "Introduza um preço válido.": "Enter a valid price.",
  "Início da pausa": "Pause starts",
  "Início: agora": "Start: now",
  "Início: {0}": "Start: {0}",
  "Itens": "Items",
  "Jantar": "Dinner",
  "Juntar · {0}": "Join · {0}",
  "Já chegou": "Arrived",
  "Já escolheste as etiquetas deste prato. A IA não as muda.": "You've already chosen the labels for this dish. The AI won't change them.",
  "Já não há horas para hoje neste turno.": "No more times available today in this shift.",
  "Já tem uma reserva neste restaurante para este turno.": "You already have a reservation at this restaurant for this shift.",
  "Já tentámos atribuir um estafeta ao pedido de \"{0}\" durante {1} minutos sem sucesso.": "We've been trying to assign a courier to the order from \"{0}\" for {1} minutes without success.",
  "Já transferido": "Already transferred",
  "Já transferido, por transferir e a entregar à Bora": "Already transferred, still to transfer and to hand over to Bora",
  "KPIs de reservas e cobertos": "Reservation and covers KPIs",
  "Levantado ✓": "Picked up ✓",
  "Levantamento confirmado — bom dia!": "Pickup confirmed — good morning!",
  "Ligar cliente": "Call customer",
  "Ligar estafeta": "Call courier",
  "Limita reservas por slot para evitar sobrecargas.": "Limit reservations per slot to avoid overload.",
  "Limpar datas": "Clear dates",
  "Loja a receber pedidos outra vez.": "Store is receiving orders again.",
  "Loja desconhecida.": "Unknown store.",
  "Loja em pausa até às {0}. Volta sozinha.": "Store paused until {0}. It resumes on its own.",
  "Loja em pausa — volta às {0}": "Store paused — back at {0}",
  "MB Way actualizado": "MB Way updated",
  "MB Way para receber os acertos": "MB Way to receive settlements",
  "MB Way para receber: {0}": "MB Way to receive: {0}",
  "Marcar chegada": "Mark arrived",
  "Marcar como Pronto": "Mark as Ready",
  "Marcar em falta": "Mark out of stock",
  "Marcações, serviços, profissionais e financeiro": "Bookings, services, staff and finances",
  "Menu": "Menu",
  "Mesa actualizada.": "Table updated.",
  "Mesa criada.": "Table created.",
  "Mesa libertada (ocupada {0} min).": "Table freed (occupied {0} min).",
  "Mesa libertada.": "Table freed.",
  "Mesa {0}": "Table {0}",
  "Mesa {0} ({1})": "Table {0} ({1})",
  "Mesa {0} será removida.": "Table {0} will be removed.",
  "Mesa {0}, {1} às {2}, {3} pessoas.": "Table {0}, {1} at {2}, {3} people.",
  "Mesas e reservas dos clientes": "Tables and customer reservations",
  "Min {0} · Max {1} · {2} itens": "Min {0} · Max {1} · {2} items",
  "Modo ocupado": "Busy mode",
  "Modo ocupado desligado. Os clientes voltam a ver o tempo normal.": "Busy mode off. Customers see the normal time again.",
  "Modo ocupado: +{0} min{1}. Desliga-se sozinho.": "Busy mode: +{0} min{1}. It turns off on its own.",
  "Morada fiscal (a da loja): {0}": "Tax address (the store's): {0}",
  "Motivo do bloqueio": "Reason for the block",
  "Mudar quando fica pronto": "Change ready time",
  "Muito trabalho? Pausa a loja uns minutos.": "Too busy? Pause the store for a few minutes.",
  "Muito vistos, pouco pedidos": "Highly viewed, rarely ordered",
  "Muitos pedidos? Avisa os clientes de que vai demorar mais. Volta ao normal sozinho ao fim de 2 horas.": "Lots of orders? Let customers know it will take longer. It goes back to normal on its own after 2 hours.",
  "Máx. cobertos (opcional)": "Max covers (optional)",
  "Máx. reservas (opcional)": "Max reservations (optional)",
  "Máximo de escolhas": "Maximum choices",
  "Média por pedido": "Average per order",
  "Mês anterior": "Previous month",
  "Mês seguinte": "Next month",
  "Mínimo de escolhas": "Minimum choices",
  "NIF / dados fiscais": "NIF (tax number) / tax details",
  "NIF copiado.": "NIF copied.",
  "NIF {0} · {1}": "NIF {0} · {1}",
  "Nada por acertar.": "Nothing to settle.",
  "Nenhum pedido agendado de momento.": "No scheduled orders at the moment.",
  "Nenhum pedido pendente no momento.": "No pending orders at the moment.",
  "Nenhum produto encontrado.": "No products found.",
  "Nestes dias a loja aparece fechada o dia todo. Fica guardado logo.": "On these days the store shows as closed all day. It's saved right away.",
  "No fim, a Bora deve-te": "In the end, Bora owes you",
  "No fim, deves à Bora": "In the end, you owe Bora",
  "No máximo {0} dias.": "At most {0} days.",
  "No-shows": "No-shows",
  "Nome da categoria": "Category name",
  "Nome do cliente": "Customer name",
  "Nome do grupo": "Group name",
  "Nome do plano": "Plan name",
  "Nome do produto": "Product name",
  "Notas adicionais (opcional)": "Additional notes (optional)",
  "Notas guardadas.": "Notes saved.",
  "Notas privadas": "Private notes",
  "Nova regra de pacing": "New pacing rule",
  "Nova reserva de {0}": "New reservation from {0}",
  "Novo grupo": "New group",
  "Novo pedido": "New order",
  "Novo plano": "New plan",
  "Novo produto para {0}": "New product for {0}",
  "Novo tempo de mesa": "New table time",
  "Nunca visitou": "Never visited",
  "Não apareceu": "No-show",
  "Não consegui carregar os pedidos agendados. Puxa para atualizar.": "Couldn't load the scheduled orders. Pull to refresh.",
  "Não conseguimos ler os detalhes agora. Verifica a rede.": "We can't read the details right now. Check your connection.",
  "Não foi possível abrir a câmara.": "Couldn't open the camera.",
  "Não foi possível abrir a galeria.": "Couldn't open the gallery.",
  "Não foi possível abrir o WhatsApp neste telemóvel.": "Couldn't open WhatsApp on this phone.",
  "Não foi possível abrir {0}": "Couldn't open {0}",
  "Não foi possível abrir. Verifica a ligação e tenta de novo.": "Couldn't open. Check your connection and try again.",
  "Não foi possível aceitar o pedido — #{0}.{1}": "Couldn't accept the order — #{0}.{1}",
  "Não foi possível apagar o produto.": "Couldn't delete the product.",
  "Não foi possível apagar: {0}": "Couldn't delete: {0}",
  "Não foi possível atualizar a disponibilidade.": "Couldn't update availability.",
  "Não foi possível atualizar o resumo.": "Couldn't update the summary.",
  "Não foi possível carregar o estado. Tenta novamente.": "Couldn't load the status. Try again.",
  "Não foi possível carregar o extrato.": "Couldn't load the statement.",
  "Não foi possível carregar o extrato. Tenta novamente.": "Couldn't load the statement. Try again.",
  "Não foi possível carregar os produtos.": "Couldn't load the products.",
  "Não foi possível chamar o estafeta. Tenta de novo.": "Couldn't call the courier. Try again.",
  "Não foi possível enviar o pedido. Tente de novo.": "Couldn't send the request. Try again.",
  "Não foi possível gravar a aceitação. Verifique a ligação e tente outra vez.": "Couldn't save the acceptance. Check your connection and try again.",
  "Não foi possível guardar a hora. Tenta de novo.": "Couldn't save the time. Try again.",
  "Não foi possível guardar o destaque.": "Couldn't save the highlight.",
  "Não foi possível guardar o produto: {0}": "Couldn't save the product: {0}",
  "Não foi possível guardar os dias fechados. Tenta de novo.": "Couldn't save the closed days. Try again.",
  "Não foi possível guardar os horários. Verifica a ligação e tenta de novo.": "Couldn't save the hours. Check your connection and try again.",
  "Não foi possível guardar: {0}": "Couldn't save: {0}",
  "Não foi possível ler as percentagens da plataforma.": "Couldn't read the platform percentages.",
  "Não foi possível ler as percentagens da plataforma. Verifica a ligação e tenta outra vez.": "Couldn't read the platform percentages. Check your connection and try again.",
  "Não foi possível ler os dados fiscais. Verifica a ligação e tenta de novo.": "Couldn't read the tax details. Check your connection and try again.",
  "Não foi possível mudar a pausa. Tenta de novo.": "Couldn't change the pause. Try again.",
  "Não foi possível mudar o estado da loja. Verifica a ligação e tenta de novo.": "Couldn't change the store status. Check your connection and try again.",
  "Não foi possível mudar o estado da loja. Verifique a ligação e tente de novo.": "Couldn't change the store status. Check your connection and try again.",
  "Não foi possível mudar o modo ocupado. Tenta de novo.": "Couldn't change busy mode. Try again.",
  "Não foi possível pedir a sugestão. Tenta outra vez.": "Couldn't get the suggestion. Try again.",
  "Não foi possível ver as mesas. Tente de novo.": "Couldn't load the tables. Try again.",
  "Não foi possível ver o estado da sua loja. Verifique a internet.": "Couldn't check your store's status. Check your internet connection.",
  "Não foi possível verificar o estado. Tenta novamente.": "Couldn't check the status. Try again.",
  "Não há mesas livres para este grupo neste turno. Escolha outro turno ou dia.": "No free tables for this group in this shift. Choose another shift or day.",
  "Não pode fazer reservas": "Can't make reservations",
  "Não tens conta? Criar conta de parceiro": "Don't have an account? Create a partner account",
  "Número / Identificação": "Number / Identification",
  "Número da mesa é obrigatório.": "Table number is required.",
  "Número de telemóvel": "Mobile number",
  "O botão \"Ir buscar\" aparece aos clientes.": "The \"Pickup\" button is shown to customers.",
  "O botão \"Reservar mesa\" aparece aos clientes.": "The \"Reserve a table\" button is shown to customers.",
  "O cliente cancelou sem custo. Já não precisa de preparar.": "The customer cancelled at no cost. You no longer need to prepare it.",
  "O cliente espera. Pedido agendado para as {0} — o estafeta é chamado perto da hora.": "The customer is waiting. Order scheduled for {0} — the courier is called close to the time.",
  "O cliente marcou para {0}.": "The customer booked for {0}.",
  "O cliente paga e recebes este valor": "The customer pays and you receive this amount",
  "O cliente paga em dinheiro (aprox.)": "The customer pays in cash (approx.)",
  "O cliente paga menos na entrega.": "The customer pays less on delivery.",
  "O cliente paga o preço do catálogo e a farmácia recebe o valor inteiro dos produtos.": "The customer pays the catalogue price and the pharmacy receives the full value of the products.",
  "O cliente pediu-te ao balcão ou por telefone? Chama um estafeta para lhe levar a encomenda. O cliente paga em dinheiro os produtos ao teu preço, mais a comissão Bora (10%), a taxa de serviço (5%) e a entrega. Tu ficas com o valor dos produtos.": "Did the customer order at the counter or by phone? Call a courier to take the order to them. The customer pays cash for the products at your price, plus the Bora commission (10%), the service fee (5%) and delivery. You keep the value of the products.",
  "O cliente prefere sem {0}. Tire-o em \"Marcar em falta\" — o cliente recebe a diferença.": "The customer prefers no {0}. Remove it under \"Mark out of stock\" — the customer gets the difference.",
  "O cliente recebe um aviso para aceitar ou recusar.": "The customer gets a notice to accept or decline.",
  "O cliente será notificado com este tempo.": "The customer will be notified with this time.",
  "O cliente tem de escolher para adicionar": "The customer must choose to add",
  "O cliente vê estas etiquetas no prato. Não substituem os alergénios.": "The customer sees these labels on the dish. They don't replace allergen information.",
  "O cliente vê o preço normal riscado e este preço novo. A app mostra também, sozinha, o preço mais baixo dos últimos 30 dias, como a lei pede.": "The customer sees the normal price crossed out and this new price. The app also automatically shows the lowest price of the last 30 days, as the law requires.",
  "O cliente vê {0}": "The customer sees {0}",
  "O cliente vê {0} em vez de {1}.": "The customer sees {0} instead of {1}.",
  "O cliente vê: {0}": "The customer sees: {0}",
  "O cliente vê: {0} por kg": "The customer sees: {0} per kg",
  "O cliente é avisado e escolhe: esperar, tirar o produto ou cancelar sem custo.": "The customer is notified and chooses: wait, remove the product or cancel at no cost.",
  "O fecho é feito todas as segundas-feiras.": "Settlement is done every Monday.",
  "O meu fecho semanal": "My weekly settlement",
  "O modo ocupado não está ligado na plataforma.": "Busy mode isn't enabled on the platform.",
  "O máximo ({0}) não pode exceder o nº de itens ({1}).": "The maximum ({0}) can't exceed the number of items ({1}).",
  "O mínimo não pode ser maior que o máximo.": "The minimum can't be greater than the maximum.",
  "O pedido volta a seguir já, sem esperar. O cliente é avisado.": "The order resumes right away, without waiting. The customer is notified.",
  "O prato precisa de uma descrição guardada para a IA sugerir.": "The dish needs a saved description for the AI to make suggestions.",
  "O preço do quilo. As porções e o preço para o cliente são calculados sozinhos.": "The price per kilo. Portions and the customer price are calculated automatically.",
  "O preço promocional já não é menor que o preço normal.": "The promotional price is no longer lower than the normal price.",
  "O preço promocional tem de ficar abaixo do preço que o cliente vê hoje.": "The promotional price must be below the price the customer sees today.",
  "O preço promocional tem de ser maior que zero e menor que o preço normal ({0}).": "The promotional price must be greater than zero and lower than the normal price ({0}).",
  "O produto ficou guardado, mas não foi possível guardar as etiquetas.": "The product was saved, but the labels couldn't be saved.",
  "O que aconteceu e porque achas que a decisão deve mudar": "What happened and why you think the decision should change",
  "O que dizem as avaliações": "What the reviews say",
  "O que falta para a loja abrir ao público": "What's missing for the store to open to the public",
  "O que falta:": "What's missing:",
  "O que ganhaste": "What you earned",
  "O que não há?": "What's unavailable?",
  "O que pretende fazer?": "What would you like to do?",
  "O que só chega mais tarde?": "What only arrives later?",
  "O restaurante ainda não tem mesas na app.": "The restaurant doesn't have tables in the app yet.",
  "O restaurante está fechado neste turno. Escolha outro dia ou turno.": "The restaurant is closed for this shift. Choose another day or shift.",
  "O resumo por IA está desligado.": "The AI summary is turned off.",
  "O teu negócio": "Your business",
  "O teu restaurante": "Your restaurant",
  "O teu salão": "Your salon",
  "O teu supermercado": "Your supermarket",
  "O total certo aparece quando chamares o estafeta. O estafeta paga-te esse total na recolha e cobra o mesmo ao cliente.": "The exact total appears when you call the courier. The courier pays you that total at pickup and charges the same to the customer.",
  "O total passa o limite de pagamento em dinheiro. Divide a encomenda.": "The total exceeds the cash payment limit. Split the order.",
  "Obrigado por se registar!": "Thanks for signing up!",
  "Ok": "Ok",
  "Ontem": "Yesterday",
  "Opções · {0}": "Options · {0}",
  "Origem: ": "Source: ",
  "Os acertos fecham à segunda-feira.": "Settlements close on Mondays.",
  "Os acertos fecham à segunda-feira. Desde 20/09 as corridas TVDE entram no acerto; as de semanas anteriores ficam aqui, à parte, até serem pagas.": "Settlements close on Mondays. Since 20/09, TVDE rides are included in the settlement; those from earlier weeks stay here, separately, until they are paid.",
  "Os clientes deixam de poder fazer pedidos até voltar a abrir. Os pedidos que já tem continuam.": "Customers can't place orders until you reopen. Orders you already have will continue.",
  "Os clientes veem \"Fechada temporariamente\" e não fazem pedidos. A loja volta sozinha.": "Customers see \"Temporarily closed\" and can't place orders. The store reopens on its own.",
  "Os pagamentos são processados por uma entidade certificada. Depois de configurado, o dinheiro das tuas vendas cai diretamente na tua conta bancária, todas as semanas.": "Payments are processed by a certified provider. Once set up, the money from your sales goes straight to your bank account every week.",
  "Os seus dados": "Your details",
  "Ou colar URL": "Or paste URL",
  "Outra hora": "Another time",
  "Pacing": "Pacing",
  "Padrão": "Default",
  "Pagamento ainda por transferência bancária.": "Payment is still by bank transfer.",
  "Pagamento online pendente": "Online payment pending",
  "Pagamento semanal.": "Weekly payment.",
  "Pago online": "Paid online",
  "Pago pela Stripe ✅ a {0}": "Paid via Stripe ✅ on {0}",
  "Pague por MB Way para {0}": "Pay by MB Way to {0}",
  "Para a loja poder abrir ao público, falta:": "For the store to open to the public, you still need:",
  "Para grupos com mais de 12 pessoas, combina mesas no editor da planta antes de sentar.": "For groups of more than 12 people, combine tables in the floor plan editor before seating.",
  "Para: {0}": "For: {0}",
  "Parte da Bora {0} sobre {1} de vendas · fica para ti {2}": "Bora's share {0} of {1} in sales · you keep {2}",
  "Pausa": "Pause",
  "Pausar": "Pause",
  "Pausar a loja": "Pause the store",
  "Pedido aceite — #{0}. {1}.": "Order accepted — #{0}. {1}.",
  "Pedido aceite — pronto em {0} min": "Order accepted — ready in {0} min",
  "Pedido agendado: {0}. Comece a preparar.": "Scheduled order: {0}. Start preparing.",
  "Pedido de grupo": "Group request",
  "Pedido de grupo, {0} às {1}, {2} pessoas.": "Group request, {0} at {1}, {2} people.",
  "Pedido de reserva enviado": "Reservation request sent",
  "Pedidos agendados": "Scheduled orders",
  "Pedidos do mês": "Orders this month",
  "Pedidos entregues ({0})": "Delivered orders ({0})",
  "Pedir reserva (grátis)": "Request reservation (free)",
  "Pedir revisão": "Request review",
  "Pendentes": "Pending",
  "Pendentes, hoje, histórico": "Pending, today, history",
  "Perfil, dados da conta e terminar sessão": "Profile, account details and log out",
  "Permitir levantamento no carro (Curbside)": "Allow curbside pickup",
  "Período: ": "Period: ",
  "Pesquisar produto…": "Search product…",
  "Pessoas {0}-{1} • {2} min": "Guests {0}-{1} • {2} min",
  "Pessoas: {0} - {1}": "Guests: {0} - {1}",
  "Plano vazio.\nUsa o + para adicionar mesas.": "Empty layout.\nUse + to add tables.",
  "Planta de sala": "Floor plan",
  "Por aceitar — aceita no ecrã principal": "Pending acceptance — accept on the main screen",
  "Por transferir": "To be transferred",
  "Pratos cuja ficha foi aberta muitas vezes nos últimos {0} dias e quase ninguém pediu. Vê a foto, a descrição e o preço.": "Dishes whose page was opened many times in the last {0} days but almost nobody ordered. Check the photo, description and price.",
  "Preenche os dados abaixo e toca em \"Guardar dados fiscais\". A lei (DAC7) obriga a Bora a tê-los.": "Fill in the details below and tap \"Save tax details\". The law (DAC7) requires Bora to have them.",
  "Preferências, dietas, alergias...": "Preferences, diets, allergies...",
  "Preço inválido": "Invalid price",
  "Preço normal: {0}": "Regular price: {0}",
  "Preço promocional (€)": "Promotional price (€)",
  "Preço promocional que recebes (€)": "Promotional price you receive (€)",
  "Privado": "Private",
  "Procurar por nome ou telefone": "Search by name or phone",
  "Produto adicionado com sucesso.": "Product added successfully.",
  "Produto apagado.": "Product deleted.",
  "Produto atualizado.": "Product updated.",
  "Produtos (preço da loja)": "Products (store price)",
  "Produtos de {0}": "Products from {0}",
  "Produtos mais vendidos": "Best-selling products",
  "Promoção agendada: ainda não começou.": "Promotion scheduled: not started yet.",
  "Promoção ativa agora.": "Promotion active now.",
  "Promoção desligada pela Bora. Fala com o suporte se for engano.": "Promotion turned off by Bora. Contact support if this is a mistake.",
  "Promoção guardada.": "Promotion saved.",
  "Promoção terminada.": "Promotion ended.",
  "Pronto às {0} · mudar": "Ready at {0} · change",
  "Quando a loja abre e fecha": "When the store opens and closes",
  "Quando chamamos o estafeta?": "When do we call the courier?",
  "Quando fica pronto? Chamamos o estafeta perto dessa hora.": "When will it be ready? We'll call the courier around that time.",
  "Quarta-feira": "Wednesday",
  "Quinta-feira": "Thursday",
  "Receber {0} na loja": "Receive {0} at the store",
  "Receberás uma notificação assim que formos aprovados.": "You'll get a notification as soon as we're approved.",
  "Recebes": "You receive",
  "Recebes {0}": "You receive {0}",
  "Recebes: {0}": "You receive: {0}",
  "Recebes: {0} por kg": "You receive: {0} per kg",
  "Recebido": "Received",
  "Rejeitadas": "Rejected",
  "Rejeitar reserva": "Reject reservation",
  "Remover esta regra?": "Remove this rule?",
  "Remover este tempo?": "Remove this time?",
  "Remover pausa": "Remove pause",
  "Requer receita médica": "Requires prescription",
  "Reserva aceite. Cliente foi avisado.": "Reservation accepted. Customer has been notified.",
  "Reserva grátis: não paga nada para reservar. O restaurante confirma o pedido.": "Free reservation: you pay nothing to reserve. The restaurant confirms the request.",
  "Reservar mesa — {0}": "Book a table — {0}",
  "Reservas": "Reservations",
  "Reservas Pro": "Reservations Pro",
  "Resposta da equipa Bora": "Bora team reply",
  "Resposta da equipa Bora ({0})": "Bora team reply ({0})",
  "Resumo (estimativa)": "Summary (estimate)",
  "Resumo do catálogo": "Catalog summary",
  "Resumo escrito por IA com base em {0} comentários. Pode errar: confirma nas avaliações.": "AI-written summary based on {0} comments. It may be wrong: check the reviews.",
  "Retomar": "Resume",
  "Segunda-feira": "Monday",
  "Seleciona os alergénios presentes neste produto (Reg. UE 1169/2011).": "Select the allergens present in this product (EU Reg. 1169/2011).",
  "Selo (ex.: Hambúrguer do mês)": "Badge (e.g. Burger of the month)",
  "Sem categoria": "No category",
  "Sem comissão sobre as vendas. {0}": "No commission on sales. {0}",
  "Sem dados ainda — o fecho aparece aqui após as primeiras vendas.": "No data yet — the closing summary will appear here after the first sales.",
  "Sem dados no período seleccionado.": "No data in the selected period.",
  "Sem dados.": "No data.",
  "Sem destaque": "No highlight",
  "Sem estafetas disponíveis": "No couriers available",
  "Sem foto": "No photo",
  "Sem grupos de opções": "No option groups",
  "Sem ligação ao servidor — os pedidos aparecem assim que voltar.": "No connection to the server — orders will appear as soon as it's back.",
  "Sem ligação ao servidor: {0}": "No connection to the server: {0}",
  "Sem ligação. Tenta novamente.": "No connection. Try again.",
  "Sem mesas com capacidade suficiente.": "No tables with enough capacity.",
  "Sem mesas configuradas": "No tables set up",
  "Sem movimentos neste período.": "No transactions in this period.",
  "Sem parcelas nesta semana.": "No line items this week.",
  "Sem pedidos neste período.": "No orders in this period.",
  "Sem perfis para mostrar.": "No profiles to show.",
  "Sem planos de sala": "No floor plans",
  "Sem regras de pacing.": "No pacing rules.",
  "Sem reservas futuras agendadas.": "No upcoming reservations scheduled.",
  "Sem saldo esta semana": "No balance this week",
  "Sem tempos definidos.": "No times set.",
  "Sem trabalhos neste período.": "No jobs in this period.",
  "Sem vendas neste período.": "No sales in this period.",
  "Semana": "Week",
  "Semana {0}": "Week {0}",
  "Semanas anteriores": "Previous weeks",
  "Sentada": "Seated",
  "Sentado na mesa {0}.": "Seated at table {0}.",
  "Sentar": "Seat",
  "Sentar agora": "Seat now",
  "Sentar cliente sem reserva": "Seat customer without reservation",
  "Sentar na mesa": "Seat at table",
  "Sexta-feira": "Friday",
  "Submetido para Análise": "Submitted for review",
  "Sugerido pela IA a partir da descrição. Confirma ou corrige.": "Suggested by AI from the description. Confirm or correct.",
  "Sugerir com IA": "Suggest with AI",
  "Só medicamentos não sujeitos a receita (OTC) devem ser vendidos aqui.": "Only non-prescription (OTC) medicines should be sold here.",
  "Takeaway · {0}": "Takeaway · {0}",
  "Taxa de pagamento": "Payment fee",
  "Taxa de serviço (5%)": "Service fee (5%)",
  "Telefone do cliente": "Customer phone",
  "Tem demasiadas reservas à espera de resposta.": "You have too many reservations awaiting a response.",
  "Tempo de mesa: {0} min": "Table time: {0} min",
  "Tempo de preparação padrão": "Default preparation time",
  "Tempos de mesa": "Table times",
  "Tempos de mesa e pacing": "Table times and pacing",
  "Terminar": "End",
  "Terminar promoção": "End promotion",
  "Terça-feira": "Tuesday",
  "Tirar": "Remove",
  "Tirar destaque": "Remove highlight",
  "Tirar pausa": "Remove pause",
  "Toca em \"Continuar\" para completar.": "Tap \"Continue\" to complete.",
  "Toca para abrir Reservas Pro": "Tap to open Reservations Pro",
  "Toca para abrir e aceitar o pedido.": "Tap to open and accept the order.",
  "Todos os dias": "Every day",
  "Totais — {0}": "Totals — {0}",
  "Total a cobrar ao cliente em dinheiro: {0}\n\nProdutos {1} · comissão {2} · taxa de serviço {3} · entrega {4}.\n\nO estafeta paga-te este total na recolha e cobra o mesmo ao cliente. Ficas com {5}; o resto acerta-se no fecho semanal.": "Total to charge the customer in cash: {0}\n\nProducts {1} · commission {2} · service fee {3} · delivery {4}.\n\nThe courier pays you this total at pickup and charges the same to the customer. You keep {5}; the rest is settled in the weekly close.",
  "Transferências automáticas (Stripe) desligadas — os pagamentos saem por MB Way / transferência, marcados pela Bora.": "Automatic transfers (Stripe) are off — payments go out by MB Way / bank transfer, marked by Bora.",
  "Turno": "Shift",
  "Um dos produtos já não está disponível. Atualiza a lista e tenta de novo.": "One of the products is no longer available. Refresh the list and try again.",
  "Um grupo obrigatório precisa de mínimo ≥ 1.": "A required group needs a minimum ≥ 1.",
  "Um produto só chega mais tarde": "One product only arrives later",
  "Usar URL": "Use URL",
  "Utilize o email registado para gerir o seu negócio.": "Use your registered email to manage your business.",
  "VIP, bloqueios e notas": "VIP, blocks and notes",
  "Vais entregar à Bora": "You will hand over to Bora",
  "Venda": "Sale",
  "Vendido ao peso": "Sold by weight",
  "Ver Histórico ({0})": "View history ({0})",
  "Ver detalhe de ganhos": "View earnings details",
  "Ver extrato pedido a pedido": "View order-by-order statement",
  "Ver os {0} pedidos": "View all {0} orders",
  "Ver resumo ({0})": "View summary ({0})",
  "Ver semanas anteriores ({0})": "View previous weeks ({0})",
  "Verificaremos os teus documentos e dados (24-48h típico).": "We'll check your documents and details (typically 24-48h).",
  "Volta a aparecer sozinho amanhã.": "It will reappear on its own tomorrow.",
  "Voltar a escolher: cliente, estafeta ou parceiro": "Choose again: customer, courier or partner",
  "Voltar ao Login": "Back to login",
  "Walk-in": "Walk-in",
  "Walk-in reservado: {0}%": "Walk-in reserved: {0}%",
  "Walk-ins": "Walk-ins",
  "WhatsApp da Bora": "Bora's WhatsApp",
  "WhatsApp do cliente": "Customer's WhatsApp",
  "Zona": "Zone",
  "comprovativo de atividade": "proof of activity",
  "das {0} às {1}{2}": "from {0} to {1}{2}",
  "ex: Escolha os Acompanhamentos": "e.g. Choose your sides",
  "pedido {0}": "order {0}",
  "ver parcelas": "view line items",
  "{0} ({1} semana(s))": "{0} ({1} week(s))",
  "{0} Toque para completar.": "{0} Tap to complete.",
  "{0} a entregar à Bora": "{0} to hand over to Bora",
  "{0} a receber da Bora": "{0} to receive from Bora",
  "{0} creditados ao cliente.": "{0} credited to the customer.",
  "{0} esgotado": "{0} sold out",
  "{0} está sob análise": "{0} is under review",
  "{0} lugares • {1}": "{0} seats • {1}",
  "{0} minutos": "{0} minutes",
  "{0} pedidos agendados a 30 minutos ou menos. Comece a preparar.": "{0} scheduled orders within 30 minutes or less. Start preparing.",
  "{0} sem comissão a contar do dia em que a loja abrir ao público. Depois, {1} sobre as vendas. {2}": "{0} commission-free from the day the store opens to the public. After that, {1} on sales. {2}",
  "{0} sem comissão até {1}. Depois, {2} sobre as vendas. {3}": "{0} commission-free until {1}. After that, {2} on sales. {3}",
  "{0} semanas": "{0} weeks",
  "{0} só chega às {1}. À espera da resposta do cliente — o pedido fica guardado até lá.": "{0} only arrives at {1}. Waiting for the customer's reply — the order is held until then.",
  "{0} un.": "{0} pcs",
  "{0} visitas • {1} no-shows • {2} cancels": "{0} visits • {1} no-shows • {2} cancels",
  "{0} vistas · {1} pedidos": "{0} views · {1} orders",
  "{0} · até {1}": "{0} · until {1}",
  "{0} · mudar": "{0} · change",
  "{0} → Bora {1}": "{0} → Bora {1}",
  "~{0} min": "~{0} min",
  "À procura de estafeta...": "Looking for a courier...",
  "É da Bora (abate no acerto)": "Bora's (deducted from settlement)",
  "Últimos 30 dias": "Last 30 days",
  "Últimos 7 dias": "Last 7 days",
  "Últimos 90 dias": "Last 90 days",
  "• {0} × {1} — {2}": "• {0} × {1} — {2}",
  "🔔 Novo pedido!": "🔔 New order!",
  "🔥 Produto em destaque": "🔥 Featured product",
  "Esta semana ({0} → {1}): {2} · {3} brutos": "This week ({0} → {1}): {2} · {3} gross",
  "Semana {0} → {1} · {2}": "Week {0} → {1} · {2}",
  "Último fecho ({0} → {1}): {2} · {3} em serviços": "Last settlement ({0} → {1}): {2} · {3} in services",
  "1 pedido": "1 order",
  "{0} pedidos": "{0} orders",
  "1 marcação": "1 booking",
  "{0} marcações": "{0} bookings",
  " (pausa {0}–{1})": " (break {0}–{1})",
  " até às {0}": " until {0}",
  "1 mês": "1 month",
  "1 pedido entregue": "1 order delivered",
  "1 reserva pendente": "1 pending reservation",
  "A Bora deve-te": "Bora owes you",
  "A candidatura foi recusada. Contacta o suporte para mais informação.": "The application was rejected. Contact support for more information.",
  "A mais para o cliente": "Extra for the customer",
  "A sua parte": "Your share",
  "A tua conta está suspensa até {0}. Fala connosco se tiveres dúvidas.": "Your account is suspended until {0}. Talk to us if you have questions.",
  "Acerto semanal": "Weekly settlement",
  "Acertos": "Settlements",
  "Ainda em análise. Tenta novamente dentro de algum tempo.": "Still under review. Try again in a while.",
  "Aprovação": "Approval",
  "Cobertos servidos": "Covers served",
  "Começar": "Start",
  "Comissão Bora {0}{1}": "Bora commission {0}{1}",
  "Continuamos a procurar estafeta…": "Still looking for a courier…",
  "Deves à Bora": "You owe Bora",
  "Devolvido ao cliente": "Refunded to the customer",
  "Entrega e taxas (pagas pelo cliente à Bora)": "Delivery and fees (paid by the customer to Bora)",
  "Estafeta a caminho — #{0}": "Courier on the way — #{0}",
  "Fica para a Bora (entregas no acerto)": "Bora's share (you hand it over in the settlement)",
  "Fica para ti": "Yours to keep",
  "Loja aberta": "Store open",
  "Loja fechada": "Store closed",
  "Loja ligada, fora do horário": "Store on, outside opening hours",
  "Líquido": "Net",
  "Não foi possível aceitar o pedido — #{0}.": "Couldn't accept the order — #{0}.",
  "Não foi possível aceitar o pedido. Tente outra vez.": "Couldn't accept the order. Please try again.",
  "Não foi possível chamar o estafeta — #{0}.": "Couldn't call a courier — #{0}.",
  "Não foi possível marcar como levantado. Tente outra vez.": "Couldn't mark as picked up. Please try again.",
  "Não foi possível marcar como pronto. Tente outra vez.": "Couldn't mark as ready. Please try again.",
  "Não foi possível registar a decisão. Tente outra vez.": "Couldn't save the decision. Please try again.",
  "Não foi possível rejeitar o pedido — #{0}.": "Couldn't reject the order — #{0}.",
  "Não tem data de fim (conta encerrada).": "No end date (account closed).",
  "O cliente pagou": "The customer paid",
  "Os clientes não conseguem fazer pedidos.": "Customers can't place orders.",
  "Os clientes podem fazer pedidos agora.": "Customers can place orders now.",
  "Os pedidos marcados para mais tarde, com o aviso 30 minutos antes.": "Orders scheduled for later, with a reminder 30 minutes before.",
  "Pagaste na loja (talão)": "You paid at the store (receipt)",
  "Pagaste nas lojas (talões)": "You paid at the stores (receipts)",
  "Pago no mês": "Paid this month",
  "Parte da Bora": "Bora's share",
  "Pedido": "Order",
  "Pedido aceite — #{0}. Pronto em {1} min.": "Order accepted — #{0}. Ready in {1} min.",
  "Pedido rejeitado — #{0}.": "Order rejected — #{0}.",
  "Pedidos entregues": "Orders delivered",
  "Recebe pedidos quando chegar a hora de abrir.": "You'll get orders when it's time to open.",
  "Recebeste do cliente": "You received from the customer",
  "Recebeste dos clientes": "You received from customers",
  "Recebeste em dinheiro (abate no fecho)": "You received in cash (deducted at settlement)",
  "Rejeitado": "Rejected",
  "Saldo": "Balance",
  "Sem data de fim.": "No end date.",
  "Sem reservas hoje.": "No reservations today.",
  "Sem reservas passadas.": "No past reservations.",
  "Sem reservas pendentes.": "No pending reservations.",
  "Sentados": "Seated",
  "Talões (reembolsos)": "Receipts (refunds)",
  "Taxas de pagamento": "Payment fees",
  "Total antes": "Total before",
  "Total novo": "New total",
  "Total reservas": "Total reservations",
  "Total vendido": "Total sold",
  "Trabalhos, um a um": "Jobs, one by one",
  "Vendas": "Sales",
  "Vendas (preço da loja)": "Sales (store price)",
  "Ver os meus pagamentos": "See my payments",
  "a Bora paga-te": "Bora pays you",
  "comprovativo enviado para {0}": "receipt sent to {0}",
  "mês": "month",
  "pago a {0}{1}": "paid on {0}{1}",
  "por {0}": "via {0}",
  "sobre {0} de vendas": "on {0} of sales",
  "tu entregas à Bora": "you hand over to Bora",
  "{0} agendado{1} · próximo: {2}.": "{0} order{1} scheduled · next: {2}.",
  "{0} de {1}": "{0} of {1}",
  "{0} e {1}": "{0} and {1}",
  "{0} meses": "{0} months",
  "{0} pedidos entregues": "{0} orders delivered",
  "{0} reservas pendentes": "{0} pending reservations",
  "{0} · pago": "{0} · paid",
  "Seg": "Mon",
  "Ter": "Tue",
  "Qua": "Wed",
  "Qui": "Thu",
  "Sex": "Fri",
  "Sáb": "Sat",
  "Dom": "Sun",
  "jan": "Jan",
  "fev": "Feb",
  "mar": "Mar",
  "abr": "Apr",
  "mai": "May",
  "jun": "Jun",
  "jul": "Jul",
  "ago": "Aug",
  "set": "Sep",
  "out": "Oct",
  "nov": "Nov",
  "dez": "Dec",
  "O cliente paga este preço e a farmácia recebe o valor inteiro.": "The customer pays this price and the pharmacy receives the full amount.",
  "O preço de balcão da tua loja. A app soma a comissão por cima, sozinha.": "Your store's counter price. The app adds the commission on top automatically.",
  "Preço por kg que recebes": "Price per kg you receive",
  "Preço por kg": "Price per kg",
  "Preço que recebes": "Price you receive",
  // 03/12/2026 (app-leve-sem-fechar): loja grande por secções.
  "Ver os {0} produtos de {1}": "See all {0} products in {1}",
  // 01/12/2026 — «mais tempo»: equipa, conflito, janela, 3D Secure (PROPOSTA-6)
  "A limpeza acaba às {0}": "The cleaning ends at {0}",
  "A profissional tem outra limpeza a seguir: hoje não dá para ficar mais tempo.": "The professional has another cleaning next: she can't stay longer today.",
  "A profissional tem outra limpeza às {0}: dá no máximo +{1} h.": "The professional has another cleaning at {0}: at most +{1} h.",
  "Confirma o pagamento na app do telemóvel.": "Confirm the payment in the phone app.",
  "Em equipa, o tempo extra paga-se com cartão ou MB Way.": "For a team, extra time is paid by card or MB Way.",
  "Já passou a hora de fim desta limpeza.": "The end time of this cleaning has already passed.",
  "O teu banco pede confirmação para pagar {0}.": "Your bank asks you to confirm the payment of {0}.",
  "Pagas com: {0}": "You pay with: {0}",
  "Pedir mais 1 hora — {1}": "Ask for 1 more hour — {1}",
  "Pedir mais {0} horas — {1}": "Ask for {0} more hours — {1}",
  "Pediste mais {0} h. À espera que as profissionais aceitem ({1} de {2}) — {3}. Ainda não pagas nada.": "You asked for {0} more h. Waiting for the professionals to accept ({1} of {2}) — {3}. You don't pay anything yet.",
  "São {0} profissionais: {1} por hora cada uma. Todas têm de aceitar.": "There are {0} professionals: {1} per hour each. All of them must accept.",
  // [02/12/2026 reserva-sugerir-horario] Sugerir outro horário (parceiro + cliente).
  "Sugerir outro horário": "Suggest another time",
  "O cliente pediu às {0}, mesa {1}, {2} pessoas.": "The customer asked for {0}, table {1}, {2} people.",
  "O cliente pediu às {0}, {2} pessoas.": "The customer asked for {0}, {2} people.",
  "Não há horas livres para sugerir neste dia.": "There are no free times to suggest on this day.",
  "Não há mesas livres para este grupo nesse turno.": "No free tables for this party in that shift.",
  "{0} (a pedida)": "{0} (requested)",
  "Mensagem para o cliente (opcional)": "Message to the customer (optional)",
  "O cliente recebe um aviso e tem até 30 minutos para aceitar. Sem resposta, a reserva é cancelada e a mesa fica livre.": "The customer gets a notification and has up to 30 minutes to accept. With no answer, the reservation is cancelled and the table is freed.",
  "Enviar sugestão": "Send suggestion",
  "Sugestão enviada ao cliente.": "Suggestion sent to the customer.",
  "Sugestão enviada. O cliente tem até às {0} para responder.": "Suggestion sent. The customer has until {0} to answer.",
  "Sugeriste as {0}. À espera da resposta do cliente até às {1}.": "You suggested {0}. Waiting for the customer's answer until {1}.",
  "Hora sugerida": "Time suggested",
  "Escolhe uma hora com pelo menos 1h15 de folga: o cliente precisa de tempo para responder.": "Pick a time at least 1h15 from now: the customer needs time to answer.",
  "A essa hora a loja não recebe reservas.": "The restaurant does not take reservations at that time.",
  "Escolhe uma hora diferente da pedida.": "Pick a time different from the requested one.",
  "Essa mesa já está ocupada nesse turno. Escolhe outra.": "That table is already taken in that shift. Pick another one.",
  "Essa mesa não serve para este número de pessoas.": "That table does not fit this number of people.",
  "Só se sugere outra hora nas reservas grátis.": "Another time can only be suggested for free reservations.",
  "Não foi possível sugerir a hora. Tenta de novo.": "Could not suggest the time. Try again.",
  "Entretanto essa mesa ficou ocupada. Escolhe outra hora na app.": "Meanwhile that table was taken. Pick another time in the app.",
  "Esta sugestão já não está em aberto. Atualiza a lista.": "This suggestion is no longer open. Refresh the list.",
  "Não foi possível responder. Tenta de novo.": "Could not send your answer. Try again.",
  "O restaurante": "The restaurant",
  "{0} não tem mesa às {1} e propõe dia {3} às {2}. Aceitas?": "{0} has no table at {1} and suggests {3} at {2}. Do you accept?",
  "{0} não tem mesa às {1} e propõe as {2}. Aceitas?": "{0} has no table at {1} and suggests {2}. Do you accept?",
  "{0} não tem mesa às {1} e propõe dia {4} às {2} (mesa {3}). Aceitas?": "{0} has no table at {1} and suggests {4} at {2} (table {3}). Do you accept?",
  "{0} não tem mesa às {1} e propõe as {2} (mesa {3}). Aceitas?": "{0} has no table at {1} and suggests {2} (table {3}). Do you accept?",
  "Hora sugerida pelo restaurante": "Time suggested by the restaurant",
  "«{0}»": "“{0}”",
  "Responde até às {0}. Sem resposta, a reserva é cancelada.": "Answer by {0}. With no answer, the reservation is cancelled.",
  "Recusar a hora sugerida?": "Decline the suggested time?",
  "A reserva fica cancelada e a mesa livre.": "The reservation is cancelled and the table freed.",
  "Reserva confirmada às {0}. Até já!": "Reservation confirmed for {0}. See you soon!",
  "Reserva cancelada. Podes escolher outra hora.": "Reservation cancelled. You can pick another time.",
  "A sugestão já tinha caducado. A reserva foi cancelada.": "The suggestion had already expired. The reservation was cancelled.",
  "Hora sugerida: responde": "Time suggested: please answer",
  "O estafeta leva {0} pedidos: {1}": "The courier is taking {0} orders: {1}",
  "Este é o saco {0}. Escreva a letra no saco.": "This is bag {0}. Write the letter on the bag.",
  "Esta loja ainda não está aberta.": "This store isn't open yet.",
  "Entra com a tua conta para a ver.": "Sign in to your account to see it.",
  "Escolhe as opções de {0} na loja.": "Choose the options for {0} in the store.",
  "{0} artigos no carrinho. Escolhe as opções de {1} na loja.": "{0} items in the cart. Choose the options for {1} in the store.",
  "Pronto às {0} · precisa de mais tempo?": "Ready at {0} · need more time?",
  "Mais {0} min. Fica pronto às {1} — o estafeta vem mais tarde e o cliente foi avisado.": "{0} more min. Ready at {1} — the courier comes later and the customer was told.",
  "O estafeta já foi chamado. Fale com ele pelo pedido.": "The courier has already been called. Contact them through the order.",
  "Não foi possível dar mais tempo. Tente de novo.": "Couldn't add more time. Please try again.",
};
