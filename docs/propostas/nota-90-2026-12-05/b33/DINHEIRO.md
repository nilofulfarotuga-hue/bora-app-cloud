# B33 · Lista mais barata da Guarda: DINHEIRO

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Está tudo pronto, confirma que eu aplico.
O Danilo autorizou a preparação a 05/12/2026 às 10:02. Nada foi aplicado em produção. O interruptor
`feature_lista_mais_barata` nasce desligado (`false`).

## O que o bloco faz com dinheiro

- **Só compara e mostra.** Lê os preços do catálogo (`products`). Não escreve em `orders`,
  carteiras, ledger, tokens nem nas `platform_settings` de preços.
- **Taxa de loja extra: 1,50 €** (`lista_barata_taxa_loja_extra_cents = 150`). Só entra no total
  da comparação quando a recomendação é dividir por duas lojas. **Ainda não é cobrada.** Cobrá-la e
  criar um pedido de duas lojas com uma só entrega obriga a mexer em `create_order`, nos preços e no
  despacho, que são zonas protegidas. A app mostra "brevemente" e, por agora, deixa pôr tudo no
  carrinho da loja mais barata pelo caminho normal.
- **As duas lojas ficam a 2 km ou menos** uma da outra (distância haversine entre os `restaurants.lat/lng`).

## Regra do preço (a mesma que a app já mostra)

Loja não parceira: `PricingService.applyMarkup` = `((base × 1,15) × 100).roundToDouble() / 100`,
em double. O SQL (`_lista_barata_preco_cents`) faz o mesmo em float8: `floor(base×1,15×100 + 0,5)`.
Exemplo de arredondamento: 0,50 € dá 57,4999…, ou seja **57 cêntimos**. A conta exata daria 58, mas a
app mostra 57 e o servidor também dá 57. O teste Flutter confirma que o servidor bate com o
PricingService nas 54 linhas.
Loja parceira: entra o preço da loja, sem markup. Com promoção ativa, o preço promocional entra no
lugar da base.

## Regra da escolha

1. Para cada produto da lista, cada loja usa o produto mais barato no tamanho de referência
   (o tamanho que mais lojas têm).
2. Uma só loja: ganha a que tem mais produtos da lista. Se houver empate, ganha a mais barata.
3. Duas lojas (só pares a 2 km ou menos): cada produto vai para a loja mais barata do par. A
   recomendação é dividir quando o par tem mais produtos da lista, ou quando tem os mesmos e
   `subtotal + 1,50 €` fica mais barato.
4. Poupança = total da loja mais cara com os mesmos produtos − total recomendado.
5. Poupança de uma loja (`poupanca_uma_loja_cents`) = a mesma conta para a opção de uma loja só.
   Enquanto não houver pedido de duas lojas, é ESTA que a app mostra em cima (a que se pode
   encomendar); a divisão aparece por baixo como "em breve". O painel mostra as duas e chama
   "teórica" à da divisão. Nos cenários A e C: só Auchan 53,24 € poupa 55,35 − 53,24 = **2,11 €**.

## Contas à mão (lista de 15 produtos, `contas_a_mao.py`, sem SQL)

Preço mostrado = base × 1,15, arredondado ao cêntimo, vezes as unidades.

| # | Produto | Continente | Pingo Doce | Auchan | Mercadona |
|---|---|---|---|---|---|
| 1 | leite meio gordo 1l ×6 | 0,99 → 5,94 | 0,81 → 4,86 | 1,02 → 6,12 | 0,91 → 5,46 |
| 2 | ovos 12 un ×1 | 2,86 | 2,75 | 2,98 | 2,63 |
| 3 | arroz agulha 1kg ×2 | 1,48 → 2,96 | 1,55 → 3,10 | 1,37 → 2,74 | 1,44 → 2,88 |
| 4 | esparguete 500g ×2 | 0,79 → 1,58 | 0,86 → 1,72 | 0,68 → 1,36 | 0,75 → 1,50 |
| 5 | azeite virgem extra 750ml | 8,04 | 8,61 | 7,81 | — |
| 6 | açúcar 1kg | 1,25 | 1,14 | 1,32 | — |
| 7 | pão de forma | 1,60 | 1,48 | 1,67 | — |
| 8 | manteiga 250g | 2,52 | 2,63 | 2,29 | 2,40 |
| 9 | iogurte natural 4x120g | 1,37 | 1,25 | 1,44 | 1,14 |
| 10 | bananas | 1,48 | 1,37 | 1,55 | 1,32 |
| 11 | café moído 250g | 4,01 | 3,78 | 4,13 | — |
| 12 | papel higiénico 12 rolos | 5,74 | 6,08 | 5,16 | — |
| 13 | detergente roupa | 9,19 | 9,76 | 8,04 | — |
| 14 | atum ×3 | 1,37 → 4,11 | 1,44 → 4,32 | 1,25 → 3,75 | 1,14 → 3,42 |
| 15 | água 1,5l ×6 | 0,45 → 2,70 | 0,40 → 2,40 | 0,48 → 2,88 | 0,33 → 1,98 |
| | **Total** | **55,35 (15)** | **55,25 (15)** | **53,24 (15)** | 22,73 (só 9) |

Distâncias:

| Par | km |
|---|---|
| Continente–Pingo Doce | 1,611 |
| Continente–Auchan | 0,630 |
| Continente–Mercadona | 1,693 |
| Pingo Doce–Auchan | 1,987 |
| Pingo Doce–Mercadona | 0,154 |
| Auchan–Mercadona | **2,101 (fica de fora dos 2 km)** |

### Cenário A: as 4 lojas, 2 km, 1,50 € (o "Pronto" do bloco)

- Pingo Doce, produtos 1, 2, 6, 7, 9, 10, 11 e 15: 4,86 + 2,75 + 1,14 + 1,48 + 1,25 + 1,37 + 3,78 + 2,40 = **19,03 €**
- Auchan, produtos 3, 4, 5, 8, 12, 13 e 14: 2,74 + 1,36 + 7,81 + 2,29 + 5,16 + 8,04 + 3,75 = **31,15 €**
- Subtotal 50,18 € + 1,50 € = **51,68 €**
- A melhor loja sozinha é o Auchan, com 53,24 €. Dividir poupa **1,56 €**.
- A mais cara com os 15 produtos é o Continente, com 55,35 €. **Poupança: 3,67 €**.
- Os outros pares ficam todos mais caros: Continente+Auchan 53,86 €, Continente+Mercadona 54,06 €,
  Pingo Doce+Mercadona 54,48 €, Continente+Pingo Doce 54,67 €.

### Cenário B: sem o Pingo Doce, 2 km

O par Auchan+Mercadona fica a 2,101 km e sai. O melhor par que sobra é Continente+Auchan:
52,36 + 1,50 = 53,86 €, mais do que os 53,24 € do Auchan sozinho.
Resultado: **tudo no Auchan, 53,24 €**. Poupança: 55,35 − 53,24 = **2,11 €**.

### Cenário C: sem o Pingo Doce, 2,2 km

Auchan (produtos 3, 4, 5, 6, 7, 8, 11, 12 e 13) + Mercadona (produtos 1, 2, 9, 10, 14 e 15):
subtotal 50,47 + 1,50 = **51,97 €**.
Poupança: 55,35 − 51,97 = **3,38 €**, ou seja 1,27 € a menos do que tudo no Auchan.

### Cenário D: as 4 lojas, taxa de 4,00 €

O melhor par dá 50,18 + 4,00 = 54,18 €, mais do que os 53,24 € do Auchan sozinho.
Resultado: **tudo no Auchan, 53,24 €**. Poupança: **2,11 €**.

O SQL (`lista_mais_barata`) dá os mesmos quatro resultados, cêntimo a cêntimo (ver `prova_b33.sql`
e `saida_prova.txt`). As 54 linhas loja×produto batem com `02_esperado.sql`.

## Como mudar e como desfazer

- Painel: Clientes → Lista mais barata. Dá para ligar e desligar, mudar a taxa (0 a 5 €), os km
  (0 a 10) e as rações por dia. Mudar a taxa pede a confirmação "Isto mexe em dinheiro" e fica
  registado em `admin_audit_log`.
- Para desligar: o interruptor no painel. Para desfazer tudo: `REVERTER_b33.sql`, com backup antes.
