---
name: menu-opcoes-obrigatorias
description: Regra do "+" nos menus (Danilo, 04/12/2026): produto com QUALQUER grupo de opções nunca entra direto no carrinho, o "+" abre sempre a ficha, como na Glovo/Uber Eats. Usar ao mexer num botão de adicionar, ao montar a loja ou o catálogo de um parceiro novo, e antes de dar uma loja por pronta.
---

# O "+" nunca salta opções

Ordem do Danilo, 04/12/2026 (21:04, 21:10 e 21:47), depois de o Jyosmi Sushi pôr a "Pequena"
direto no carrinho e o Goola Açaí pôr o açaí sem acompanhamentos.

## A regra

- Vale para TODAS as lojas, parceiras e não-parceiras.
- Produto com QUALQUER grupo em `product_option_groups` (obrigatório ou opcional: tamanho,
  acompanhamentos, sabores, extras, trocar pão, molhos, bebida) → o "+" abre a ficha
  (`ProductDetailScreen`). Nunca junta ao carrinho sem o cliente escolher.
- Só produtos sem nenhum grupo de opções (ex.: uma bebida avulsa) entram direto pelo "+".
- O resumo cinzento por baixo do nome no menu ("Pequena · Média · Grande") mostra só os
  grupos obrigatórios.

## Onde vive no código

- `RestaurantStore` (`lib/stores/restaurant_store.dart`): na carga dos produtos lê os
  `product_id` de TODOS os grupos (`_comOpcoesProductIds`) e os grupos obrigatórios com os
  itens (`_requiredOptionProductIds`, `_resumoOpcoesPorProduto`). Perguntas:
  `temOpcoes(id)`, `resumoOpcoes(id)`. O `hasRequiredOptions` dos produtos montados no store
  fica true com qualquer grupo (o nome é antigo; quer dizer "o + abre a ficha").
- Cada botão de adicionar confere `product.hasRequiredOptions || store.temOpcoes(id)`:
  menu do restaurante (os dois cartões, o destaque, o caminho antigo, a lista de secção),
  loja/mercado (`store_products_screen`, `MarketProductCard`), "Juntar mais" no carrinho e o
  Amigo Bora (`assistant_encher_carrinho`: artigos com opções ficam de fora e o cliente
  escolhe-os na loja). "Repetir pedido" traz as escolhas antigas e pode juntar direto.
- Botão de adicionar novo = a mesma guarda. Nunca um `CartStore.addItem` direto de um
  produto que pode ter opções.

## Ao montar uma loja ou catálogo de um parceiro

1. Tamanhos, acompanhamentos e sabores que o cliente TEM de escolher vão em
   `product_option_groups` com `is_required = true` e `min_choices >= 1`, e os itens em
   `product_option_items` (por ordem em `sort_order`; brinde em item próprio, ex.:
   "Média (18 peças) + Pepsi grátis").
2. Extras e trocas opcionais vão em grupos com `is_required = false`.
3. Antes de dar a loja por pronta, testa na web (`app.boraguarda.com`): carrega no "+" de um
   produto com opções → tem de abrir a ficha e o carrinho fica vazio; carrega no "+" de um
   produto sem opções → entra direto. Captura das duas coisas.

Teste de unidade do resumo: `test/resumo_opcoes_test.dart`.


## Rede de segurança (20/12/2026, caso do Menu McCrispy do Rodrigo sem bebida)

Além do "+" abrir a ficha, há 3 camadas que nunca deixam passar um produto com grupo obrigatório sem escolhas:

1. **Carrinho:** `CartStore.addItem` devolve `bool` e recusa a linha sem escolhas se o produto tem grupo
   obrigatório (`OpcoesObrigatorias.exigeEscolha`, preenchido pelo `RestaurantStore` ao carregar a loja).
   `showAddedToCartSnack` não diz "no carrinho" quando foi recusado.
2. **Checkout:** `cart_screen.dart` chama `OpcoesObrigatorias.primeiraFalta(items)` antes de pagar
   ("Falta escolher: <grupo>"). Falha de rede = deixa passar (o servidor decide).
3. **Servidor:** `create_order` chama `_validar_escolhas_obrigatorias` (erro `ESCOLHA_OBRIGATORIA: Falta
   escolher: <grupo> (<produto>)`). Salta com `payment_already_confirmed` para nunca haver "pago sem pedido".
   O robô do WhatsApp só vende produtos SEM grupos; o Amigo Bora deixa os artigos com opções para o cliente
   escolher na loja.

Grupo obrigatório = `is_required` OU `min_choices >= 1`, e pelo menos 1 opção disponível; pede
`max(min_choices, 1)` escolhas. Loja nova: nenhum menu/combo sem grupos. O painel admin (Opções de produto)
mostra os menus sem grupos com "Esconder" e "Copiar grupos"; `test/menus_sem_grupos_banco_test.dart` falha se
houver algum (precisa de `BORA_SUPABASE_URL` e `BORA_SUPABASE_SERVICE_KEY`).
Teste: `test/escolhas_obrigatorias_test.dart` (inclui a lista de TODOS os ficheiros que chamam `addItem`).
