# B14 · Presente e cartão-presente — o que foi feito e porquê

Missão `nota-90-2026-12-05`. Nada aplicado em produção, nada publicado. Os dois
interruptores nascem DESLIGADOS (na app e no SQL). A parte de dinheiro está em
`DINHEIRO.md`, ao lado.

## A. Enviar um pedido como presente

**O que o cliente vê.** No ecrã de pagamento, em pedidos de restaurante e de loja,
um cartão "É um presente". Ligado, pede o nome e o telemóvel de quem recebe e uma
mensagem curta (até 200 letras, opcional). O preço não muda.

**Como se grava.** O pedido cria-se como sempre. Logo a seguir, a app chama
`presente_gravar` (3 tentativas, com tempo limite). Se falhar, o pedido segue na mesma
e o ecrã de acompanhamento mostra "O presente não ficou guardado" com "Tentar de novo".
Dado em falta com o interruptor ligado avisa-se ANTES de cobrar.

**Como chega a quem recebe.** Por um link público, sem app nem conta:
`web/presente.html?c=<código>`. O código tem 48 caracteres ao acaso. A página mostra só
o estado, a hora prevista, o nome da loja, a mensagem, o primeiro nome de quem oferece
e o PIN de entrega. Nunca a morada, o preço, o telemóvel nem apelidos. O PIN é o mesmo
que `driver_validate_delivery_pin` pede (os 4 primeiros caracteres do id do pedido).

**Sem SMS.** Não há canal de SMS e o bloco proíbe o `whatsapp_saida`. Por isso é o
comprador que partilha o link (botão "Partilhar o link" no acompanhamento do pedido).
Fica por fazer o envio automático a quem recebe.

**RGPD.** O telemóvel de quem recebe vive em `pedido_presentes`, com RLS: lê o
comprador e o admin; ninguém escreve direto. O estafeta lê nome e telemóvel só por
`presente_para_estafeta`, só o do pedido que lhe está atribuído e só com a entrega em
curso. Um cron diário apaga nome, telemóvel e mensagem N dias depois de o pedido
acabar (`presente_apagar_dias`, 7 por defeito). O admin pode apagar na hora.

**Decisões.**
- Só restaurante e loja (`restaurant`, `storeShopping`). Encomendas, TVDE e serviços
  têm outro fluxo de entrega; alargar é outra tarefa.
- O estafeta vê "É um presente. Entrega a <nome> e pede-lhe o código." e pode ligar.

## B. Cartão-presente Bora

**O que o cliente vê.** Perfil > Cartão-presente (só com o interruptor ligado):
oferecer um cartão, usar um código, e a lista dos cartões que ofereceu.
- Comprar: 10, 20, 50 € ou outro valor (5 € a 150 €), cartão ou MB WAY, com o prazo de
  validade e as condições à vista ANTES de pagar.
- Partilhar: depois de pago, o link para enviar (partilha do telemóvel ou copiar).
- Resgatar: quem recebe abre o link (`/#/cartao/<código>`), entra na conta (ou cria
  uma) e junta o valor à Carteira Bora, como saldo livre. Uma vez.

**Estados.** `por_pagar` → `pago` → `resgatado`, ou `expirado`, ou `reembolsado`.
Acrescentei `cancelado` (pagamento desistido ou falhado), para não confundir um cartão
que nunca foi pago com um que foi devolvido.

**Decisões.**
- **O código só existe em hash** (SHA-256) na base. Quem perde o link pede "Novo link":
  o código antigo deixa de valer. Não há maneira de "ver outra vez" o código.
- **Confirmar o pagamento sem tocar no `stripe-webhook`** (zona protegida): a Edge
  `cartao-presente-confirmar` vai buscar o pagamento à Stripe pelo id guardado na linha.
  Chama-a a app (depois de pagar) e um cron de 15 em 15 minutos (para quem fechou a app
  a meio). É idempotente.
- **Quem comprou pode resgatar o próprio cartão** (`cartao_presente_resgate_proprio`,
  ligado). Motivo: proibir não trava nada (basta outra conta) e só gera pedidos de
  suporte. Desliga-se no painel.
- **A conta de visitante não compra nem resgata**: é partilhada por muita gente.
- **Antifraude:** 3 cartões por conta em 24 h, 500 € por dia em todas as contas,
  5 códigos errados por hora por conta. Tudo configurável.
- **Devolução não é automática.** O painel pede e fecha; o dinheiro devolve-se à mão
  na Stripe. Assim nenhuma função nova chama devoluções.
- **O saldo não se levanta nem se passa a outra conta**: a Carteira Bora não tem essas
  operações. O texto do ecrã diz isso mesmo.
- **Contabilidade:** o painel mostra, por mês, vendidos, resgatados, por resgatar e
  expirados, em número e em euros. As linhas da Carteira levam o tipo `gift_card`.
  Como tratar o IVA e o valor dos cartões que expiram é pergunta para o contabilista.

## C. Validade de 24 meses: nota legal e fonte

**Não encontrei uma lei portuguesa que fixe um prazo mínimo de validade para
cartões-presente.** O que encontrei são fontes secundárias, que dizem que o prazo é o
que o vendedor fixa nas condições e que tem de ser dado a conhecer antes da compra:

- SAPO, "Cartão-presente: o prazo, o saldo que fica e o que diz a lei":
  https://foreveryoung.sapo.pt/cartao-presente-o-prazo-o-saldo-que-fica-e-o-que-diz-a-lei/
  (apareceu na pesquisa; **não consegui abrir a página**, por isso não confirmei o texto).
- DECO Proteste, reclamação pública sobre prazo de validade de um cartão-presente:
  https://www.deco.proteste.pt/reclamar/todas-as-reclamacoes/prazo-de-validade-em-cart-C3-A3o-de/3245cd9894cfb5db90

Nova pesquisa a 06/12/2026 (correções do bloco): continua sem aparecer lei portuguesa
própria para prazos de cartões-presente. Apareceram só reclamações públicas (por
exemplo DECO Proteste contra a Fnac por recusar trocar um cartão-oferta expirado:
https://www.deco.proteste.pt/reclamar/todas-as-reclamacoes/validade-do-cart-C3-A3o-oferta-fnac/CPTPT01097234-67)
e condições de lojas (a Vans dá 3 anos: https://www.vans.com/pt-pt/gift-card-page).
O enquadramento geral que se aplica é o dever de informar o consumidor antes da compra
(Lei de Defesa do Consumidor, Lei n.º 24/96, artigo 8.º) — por isso o prazo aparece
antes de pagar. Isto é enquadramento geral, não uma regra sobre o prazo.

**Não confirmei em fonte primária** (Diário da República, Direção-Geral do Consumidor).
Por isso: 24 meses, como o bloco pede, configuráveis (`cartao_presente_validade_meses`);
o prazo aparece antes de pagar, no ecrã de partilha e no cartão que quem recebe vê; e
a mudança de prazo só vale para cartões pagos depois dela. **Antes de ligar, convém
alguém com formação jurídica confirmar** o prazo e o que acontece ao valor dos cartões
que expiram.

## D. Painel (PT-BR)

Clientes > "Presentes e cartões-presente" (`/admin/cartoes-presente`), 4 abas:
Resumo (por mês), Cartões (lista, ficha, anular e pedir devolução, fechar como
devolvido, destravar), Presentes (lista, apagar dados), Configurar (os dois
interruptores e os valores). Ficou em "Clientes" porque a secção "Dinheiro e acertos"
tem um teto de 5 entradas guardado por teste.

## E. Ficheiros

- Servidor: `supabase/migrations/PROPOSTA_20261205_nota90_b14_presente_cartao.sql`,
  `supabase/functions/cartao-presente-pagamento/index.ts`,
  `supabase/functions/cartao-presente-confirmar/index.ts`, `web/presente.html`.
- App: `lib/services/presente_service.dart`, `lib/widgets/presente_pedido.dart`,
  `lib/models/cartao_presente.dart`, `lib/services/cartao_presente_service.dart`,
  `lib/screens/cartao_presente/` (4 ecrãs),
  `lib/screens/admin/admin_cartoes_presente_screen.dart`.
- Testes: `test/nota90_b14_presente_cartao_test.dart`.

## F. O que NÃO ficou feito

1. ~~A prova SQL local não foi corrida~~ Corrida pelo revisor a 05/12 e outra vez a
   06/12: 249 `OK` (`saida_prova.txt`).
2. Envio automático do link a quem recebe (não há SMS).
3. As Edge não foram publicadas nem testadas contra a Stripe.
4. A fonte legal da validade não foi confirmada em fonte primária.
5. O `stripe-webhook` não reconhece estes pagamentos (aviso "sem etiqueta" por venda).
   A devolução ou contestação feita fora do painel passou a ser apanhada por uma ronda
   de hora a hora que lê a Stripe (correção de 06/12, ver `DINHEIRO.md` 5d e 7b); fica
   uma janela de até 1 hora.
6. Pagamento com cartão na web: usa o serviço de pagamento que a app já tem; não foi
   experimentado num navegador.
7. Prova real com um cartão de 5 €.
