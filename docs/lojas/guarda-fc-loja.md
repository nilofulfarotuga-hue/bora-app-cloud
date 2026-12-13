# Loja Guarda FC na app Bora (13/12/2026)

Missão `loja-semanal-terca-2026-12-13` (B8). Não se mexe no site do clube: o clube
liga para a loja na app com este link.

- Link da loja: https://app.boraguarda.com/#/loja/guarda-fc-loja
- Personalizar em 3D (página da app web, sozinha): https://app.boraguarda.com/camisola3d/index.html
- Palco 3D da ficha da app (adendo 2): https://app.boraguarda.com/camisola3d/palco.html?kit=principal

## Como funciona

- Loja escondida (`so_lista_permissao`, `coming_soon`) até o Danilo a abrir.
- Dois produtos de 20,00 €: camisola principal e de guarda-redes (`gfc-camisola-gr-2026-27`).
- Ficha igual à loja do site (adendo 2): 3D a rodar com Frente / Costas / 3D, escolha do kit,
  tamanho S a XXL (M por defeito), interruptor "Personalização: nome +5 €, número +5 €", nome até
  12 letras e número 0 a 99 (um ou os dois), preço ao vivo 20 → 25 → 30 €, quantidade.
  O "+" da loja abre sempre esta ficha. Kit, tamanho, nome e número aparecem no carrinho, no
  pedido, no painel do parceiro, no talão e no painel admin.
- Levantar na loja do clube — Estádio Municipal da Guarda: sem taxa de entrega, só 0,99 € de
  serviço (texto e interruptor no painel admin, campo `levantar_texto`).
- Entrega à terça por janela (Manhã 10–12, Tarde 14–16, Noite 18–20), corte domingo 23:59:
  2,50 € de entrega + 0,99 € de taxa de serviço. Ex.: camisola 20,00 € → total 23,49 €.
- Entrega rápida (até 1 hora): 6,00 € + 0,99 €; o estafeta ganha 4,50 € fixos.
- Rota da terça: menos de 3 pedidos entrega o Danilo; 3 ou mais vai aos estafetas
  (1 = 3 €, 2 = 4 €, 3 = 6 €, 4 = 8 €, +2 € por cada a mais).
- Acerto: parceira normal, valor de balcão (camisola + personalização). Sem IBAN, fica "por pagar".
- Pagamento: dinheiro, MB Way e cartão, com as regras de sempre.
- Painel admin: Entregas → "Entregas semanais (terça)".

## Camisola 3D

Cópia de `assets/js/camisola3d.js` do repo `guarda-fc-site` (ramo `loja-india-2026-12-09`,
commit 572c5c8e) em `web/camisola3d/`, com os patches Bora/AVIDA do adendo 1. O repo
do clube não foi alterado.

## Ovos Frescos da Guarda (adendo 2)

Mesma maquinaria, em modo diário: `dias_semana = {1..7}`, janelas 10–12 / 14–16 / 18–20, cada uma
fecha 60 minutos antes de começar; o carrinho mostra 7 dias. Sem "Entregar agora", sem ir buscar,
sem rápida. Ex.: 2 caixas de 60 (2 × 14,90 €) + 2,50 € + 0,99 € = 33,29 €. Chegam quarta 16/12.
