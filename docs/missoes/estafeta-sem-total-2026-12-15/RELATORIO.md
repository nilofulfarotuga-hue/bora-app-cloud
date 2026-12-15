# Missão estafeta-sem-total-2026-12-15 — relatório

Fiz isto. O estafeta deixou de ver quanto o cliente pagou. No ecrã da entrega já não há o
quadradinho "Pedido 34,37 €": ficam os Ganhos, a Distância e os Tokens, e o "Receber" só quando é
a dinheiro. Na lista de ofertas e no cartão laranja da oferta saiu o "Total"; em dinheiro fica só
a palavra "Dinheiro", e o valor a receber só aparece depois de aceitar, como na Uber. Na janela
que aparece por cima das outras apps o número grande passou a ser "Ganhas X €". A linha pequena do
dinheiro passou a dizer "Parte já paga na app · RECEBER X €", sem o total nem quanto o cliente
pagou com saldo ou tokens. Quando a compra fica feita, aparece o que o estafeta pagou na loja
(o talão), nunca o total do cliente. As notificações de oferta já não levam o total. Nenhuma
conta de preço, ganho, comissão ou acerto mudou: é só o que se mostra.

No painel admin há um interruptor novo em Configurações, "estafeta_ve_total_cliente"
(mostra ou esconde do entregador quanto o cliente pagou). Nasce desligado. Ligado, o estafeta
volta a ver o total como antes.

Provas: o teste novo `test/estafeta_sem_total_test.dart` monta o ecrã verdadeiro do mapa nos 3
casos e grava as fotos nesta pasta: `1-mbway-sem-total.png` (pago por MB Way: nenhum valor do
cliente), `2-dinheiro-so-receber.png` (dinheiro com parte paga em saldo: só "Cobra 13,40 €",
nunca o total 18,40 €) e `3-pagar-na-loja.png` (paga 13,80 € à loja e recebe o que cobra). Um
quarto teste prova que, com o interruptor ligado, o total volta.

Ficheiros mexidos e porquê:
- `lib/screens/driver_map_screen.dart` — sai o "Pedido" com o total; "Compra finalizada" mostra
  o talão; na compra a dinheiro sai a conta do cliente (sacos, taxa de serviço, entrega, saldo),
  fica "Cliente paga na entrega".
- `lib/screens/driver_home_screen.dart` — sai o chip "Pedido"; entregas concluídas mostram loja
  e km; "Compra realizada · Pagaste X na loja"; na oferta sai o chip "Total" e a linha do
  RECEBER antes de aceitar; lê o interruptor ao abrir.
- `lib/screens/driver_main_screen.dart` — no histórico, "dinheiro X" passa a ser o que recebeu
  à porta, não o total.
- `lib/utils/conta_curta_dinheiro.dart`, `lib/widgets/payments/conta_curta_dinheiro_texto.dart`,
  `lib/widgets/order_edit/driver_order_edit_notice.dart` — a linha nova do dinheiro.
- `lib/widgets/driver_order_overlay.dart` — janela por cima das apps: "Ganhas X €" em grande e
  etiqueta "Dinheiro".
- `lib/services/notification_service.dart`, `lib/services/foreground_service.dart`,
  `lib/services/offer_presentation_gate.dart` — o total sai do texto das notificações e da
  janela; passa o meio de pagamento em vez do total.
- `lib/services/interruptores_app.dart`, `lib/utils/estafeta_ve_total.dart` (novo),
  `lib/screens/admin/admin_platform_settings_screen.dart` — o interruptor.
- `supabase/migrations/20261215130000_estafeta_ve_total_cliente_2026_12_15.sql` — a linha do
  interruptor (a false). Fica para a Claude.ai aplicar fora das horas dos pedidos.
- `tool/l10n/traducoes/pt-en-77-estafeta-sem-total.json` + `lib/l10n/strings_en.dart` (gerado)
  — as frases novas em inglês.
- Testes atualizados: `conta_curta_dinheiro_test`, `pagar_na_loja_test`,
  `m10_precos_pt_mapa_test`, `adendo4_habituais_avaliacao_funil_mapa_test`; novo
  `estafeta_sem_total_test`.

Falta isto (porquê). O servidor ainda manda o total ao estafeta por baixo: a regra de leitura
da tabela de pedidos dá-lhe a linha inteira, e o aviso de oferta do servidor (notify-driver)
leva o total nos dados e, quando o ganho vem a zero, no texto. São zonas protegidas: ficou só
escrito no e2e_log (passo C-servidor-so-reportar) o que seria preciso fazer.

Erros que encontrei pelo caminho (não corrigidos, no e2e_log, passo fora-de-scope): o
order_store.dart (fechado pela tranca) ainda passa o total para dentro, mas já não se mostra; a
taxa dos sacos do cliente continua à vista quando o estafeta declara os sacos; na oferta continua
a frase "Pagas X na loja · Cobras Y", porque ele precisa de saber se leva dinheiro; dois avisos
antigos do analisador no driver_map_screen; no TVDE (fechado) o aviso pode mostrar o preço da
corrida quando falta o ganho.

Próximo passo: a Claude.ai aplica a migração do interruptor e, se o Danilo quiser fechar de vez
por baixo, decide entre as duas formas do Bloco C.
