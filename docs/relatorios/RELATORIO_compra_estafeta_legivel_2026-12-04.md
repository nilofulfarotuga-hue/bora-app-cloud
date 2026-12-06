# Relatório — lista de compras do estafeta legível (04/12/2026)

Missão compra-estafeta-legivel-2026-12-04, fluxo do e2e_log compra-estafeta-legivel-04-12. Feito pelo Claude Code no PC.

## Fiz isto

A lista de compras do estafeta passou a mostrar tudo por inteiro. A quantidade vem à frente e em grande ("1×"), o nome do produto nunca é cortado e quebra em quantas linhas precisar. Quando o nome traz extras entre parênteses, como "King Fries (+ Cheddar + Bacon + Cebola)", aparece o nome em cima e cada extra numa linha sua, por isso o "+ Cebola" que faltava já se vê. As escolhas dos menus (tamanho, bebida, acompanhamento, molho, complementos, o que tirar) saem uma por linha, com o nome do grupo, sem reticências. As notas do cliente, como "SEM TALHERES" e "sem picles e sem mostarda", aparecem logo no topo da lista, num cartão amarelo. Os botões "Comprado" e "Não há" ficam sempre por baixo do texto do produto e já não cortam com letra grande.

O prémio do check-in deixou de ter o aviso laranja por cima. Aparece como os outros produtos, com o nome curto ("Double Cheeseburger"), uma etiqueta pequena "PRÉMIO" e, por baixo dos botões, a frase "Prémio do cliente — pagas no balcão e a Bora devolve-te". Em vez de "0,00 €" mostra o preço que o estafeta paga no balcão (4,18 € neste pedido), lido por uma função nova do servidor que só lê e só responde ao estafeta do pedido ou a um administrador. Esse valor também entra no total a pagar na caixa e no valor estimado do talão. Depois de confirmar o talão, o estafeta vê em número grande quanto a Bora lhe devolve no acerto da semana, com o valor que o servidor gravou.

As linhas de totais do fundo da lista ("Total estimado na caixa", "Bora reembolsa-te", "Cliente paga na entrega") transbordavam em ecrãs pequenos; agora quebram linha.

No painel admin, o detalhe do pedido mostra a mesma lista que o entregador vê, com o custo do prêmio no balcão e o valor que a Bora deve ao entregador pelo talão, em português do Brasil.

No servidor confirmei que o reembolso está certo e não lhe mexi: no cartão e no MB Way a Bora devolve o talão inteiro, prémio incluído; em dinheiro devolve só o prémio. O robô do talão e o robô do preço não sobem o preço das King Fries por causa do hambúrguer do prémio (o prémio tem preço 0 no catálogo e fica com a linha do hambúrguer no talão). No pedido real, o robô não mexeu em preço nenhum.

## Falta isto

Enviar o código para o servidor: o envio a partir do PC deu erro 403 (a credencial do PC só lê) e o classificador recusou enviar pela cópia que está na VPS. O código está no livro, na página patch-compra-estafeta-legivel-2026-12-04, conferido por md5, pronto para a Claude.ai juntar, abrir o pedido de revisão e publicar nas três lojas.

Corrigir o aviso falso de preço: a correção do gatilho está escrita (supabase/migrations/PROPOSTA_20261204_alerta_preco_catalogo_desconta_premio_checkin.sql), mas a tranca do Bora recusou aplicá-la porque a função já escreve a diferença na tabela dos pedidos. Tem de ser aplicada pela Claude.ai.

Correr os testes: escrevi o teste de regressão com o pedido real do Burger King, o McMenu Big Mac do McDonald's e a Box Meal Coronel do KFC, em ecrã de 320 e 360 e letra a 130 %. O PC tinha só entre 700 MB e 1 GB de memória livre, abaixo do mínimo de 3 GB, por isso o teste corre no CI do pedido de revisão. A verificação de tipos dos ficheiros mexidos passou sem erros.

As capturas do ecrã de compra no Android, no iPhone e na web só se tiram depois de publicar.

## Erros que encontrei

O Danilo fechou o talão do pedido real às 14:09, antes de a correção do gatilho estar aplicada, e saiu um aviso falso de "Preço desatualizado" de 4,59 €. Com a correção seriam 0,41 €.

O talão real mostra o Double Cheeseburger a 4,95 €, mas o vale do prémio diz 4,18 €. Em MB Way não faz mal, porque a Bora devolve o talão inteiro. A dinheiro o estafeta perderia 0,77 €, porque o reembolso do prémio segue o custo do vale. Isto é dinheiro: não mexi, fica para decidir.

O extrato do estafeta, na lista "a Bora deve-te", usa o total escrito do talão em vez do reembolso gravado; a dinheiro com prémio mostraria o valor errado.

A função que diz quanto se devolve ao estafeta por um pedido deixa qualquer conta com sessão ler o valor de qualquer pedido.

O cartão laranja "TENS DE FAZER A COMPRA" e o "Pagar ao balcão" da página inicial do estafeta ainda não somam o custo do prémio.

## Próximo passo

A Claude.ai aplica o patch do livro, abre o pedido de revisão, espera o CI verde, publica nas três e aplica a proposta do gatilho. Depois decide-se o custo do prémio do Burger King e o reembolso do prémio pago em dinheiro.
