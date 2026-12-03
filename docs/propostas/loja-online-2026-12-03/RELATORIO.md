# Missão loja-online-todos-nichos-2026-12-03 — relatório (Claude Code na nuvem, 03/12/2026)

## Feito
- **C9 Brinquedos 3+, Refinador de contexto limpo: nota 8/10.** O SQL e a LISTA das caixas 136/137 foram copiados sem mudar nada (o sha256 confere com o cabeçalho) para `C9-brinquedos.ORIGINAL.*`. A versão consertada está em `C9-brinquedos.sql` e `C9-brinquedos.LISTA.md`.
  - Só mudaram descrições (28) com avisos legais: peças pequenas com a frase dos 36 meses, ímanes, linhas elétricas no papagaio e a idade no calendário do Advento. Ficaram iguais as contas, os SKU, as fotos, os preços, o que está ligado ou desligado e o destaque. Confirmei isto campo a campo com um script.
  - Postgres 16 local, com o esquema lido do Supabase: entram 1 nicho, 7 subcategorias e 56 produtos; uma 2.ª vez entra 0, por isso pode correr duas vezes sem duplicar. O preço é 2 x custo em todos e o nicho fica com publico=false.
  - Produtos por subcategoria (total/ligados): construcao 8/0, puzzles-jogos 8/0, arte-criatividade 8/0, telecomandados-eletronicos 8/0, faz-de-conta 8/0, exterior-ativo 8/0, natal-oferta 8/6. Total 56/6. Os 50 desligados esperam o CE e o EN 71 de cada produto, como já estava escrito.
- `_esquema_loja_online.sql`: o esquema das tabelas loja_online_* lido do Supabase, só para validação local (não é migração).
- `C5-desporto-fitness.CANDIDATOS.json`: 32 candidatos achados só pela pesquisa (ponto de partida, NÃO é proposta).

## Não feito: os 10 nichos (C5, C6, C7, C8, C10, C11, C12, C13, C14, C15)
**Porquê:** nesta sessão na nuvem nada chega à CJ. Testei cada caminho:
- o terminal: curl a cache.cjdropshipping.com e a cf.cjdropshipping.com é recusado pelo proxy (403);
- o WebFetch, testado duas vezes, à página `/product/...-p-<ID>.html` e ao JSON `productDetail/<ID>.json`: dá `getaddrinfo ENOTFOUND`. É a mesma regra de rede do terminal, não é falha da CJ.

O pedido para abrir a rede foi negado de propósito pela Claude.ai, por isso não insisti. Também não usei serviços de terceiros para contornar.

Só a pesquisa (WebSearch) funciona. O teste com o Desporto mostra que ela não chega para montar um nicho: 44 pesquisas deram 32 candidatos. Desses, 11 têm preço, 6 têm SKU, 3 têm peso, 0 têm "Lists", 2 têm armazém e 0 têm fotos. A subcategoria ioga-pilates ficou sem nenhum. Sem fotos reais, SKU da variante, peso, armazém e Lists não há preço pela regra, ordem por vendas nem prova. Montar o SQL assim seria inventar, e por isso parei aí.

**Como desbloquear (uma das três):**
1. Correr a missão numa sessão que chegue à CJ, por exemplo o Claude Code no PC, que já lia `cache.cjdropshipping.com/inventory` a 17/11 a 20/11. Este ramo e o `_esquema_loja_online.sql` servem tal como estão.
2. A Claude.ai ler os JSON com o WebFetch dela e guardá-los numa caixa (caixa_guardados). Daqui leio o Supabase e monto o SQL e a LISTA.
3. Abrir a rede deste ambiente a cache.cjdropshipping.com e cf.cjdropshipping.com. Só o Danilo pode decidir isto.

## Erros e notas encontrados pelo caminho (não corrigidos)
- Na produção os 5 nichos estão todos com `publico=true`. O C4 (acessorios-moda) nasceu escondido a 20/11, por isso alguém o abriu depois. Não confirmei se foi por ordem do Danilo.
- C9: os peluches, o puzzle da raposa e as pedras de empilhar são muitas vezes brinquedos para bebés. Só podem ligar se o EN 71 disser 3+; se não disser, saem. Os quadros LCD podem levar pilha de botão (aviso e compartimento com parafuso). A boneca de 45 cm precisa de ver a foto para garantir que não copia uma marca. Nenhuma foto foi vista nesta sessão: quem aplicar abre pelo menos as dos 6 ligados.
