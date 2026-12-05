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

## 04/12/2026 — nichos prontos a aplicar (fichas da API oficial da CJ)
Fase A: 454 pids no livro (`cj-pids-escolhidos`), 10 nichos. Fase B: entrada por ajudante (`FASE_B_AJUDANTE.md`), campos
mecânicos provados por md5 contra a `api_ficha` (`fase_b.py verificar`), SQL validado 2x no Postgres local, Refinador e Juiz de
contexto limpo. Todos nascem PÚBLICOS (ordem do Danilo 04/12 09:17), menos o C14. Portes: ESTIMADOS até chegar a `api_portes`
(depois corre-se `fase_b.py portes` e gera-se outra vez). Fotos: não vistas daqui (o proxy dá 403 em cf/oss-cf.cjdropshipping.com):
quem aplica vê as fotos dos ligados antes.

- **C5 desporto-fitness — APROVADO pelo Juiz com portes reais (commit 0a406a4; depois só comentários do cabeçalho).**
  49 produtos: 33 ligados, 12 à espera de declaração Reg. 1935/2004 (11 garrafas + 1 cinto que pode trazer garrafa),
  4 desligados por tamanhos. Portes reais em 43 (6 variantes não-1.ª ficam estimadas). Preços 15,90 € a 70,04 €.
  Refinador 7 → 8,5/10 (tirou Lycra/Tritan); Juiz rejeitou 1x por "velcro", corrigido; o gerador passou a recusar marcas
  que parecem nomes comuns.
- **C6 informatica-escritorio — APROVADO pelo Juiz com portes reais (commit 062e06e).** 36 produtos: 33 ligados, 1 à espera
  de documento (apoio de pulso que traz óleo de manutenção: falta rótulo CLP; desligado depois do Juiz, por prudência, a
  partir de um aviso dele), 2 desligados por peso incoerente na ficha da CJ (preço por confirmar). Portes reais em 27 (9
  variantes não-1.ª ficam estimadas). Preços 13,80 € a 92,42 € (o de 92,42 € está desligado). Refinador 7 → 8,5/10.
- **C7 roupa-basica-inverno — APROVADO pelo Juiz com a correção que ele pediu (meias 2507150937311604100 desligadas:
  composição contraditória).** 48 produtos: só 7 ligados; 9 à espera da composição das fibras (Reg. (UE) 1007/2011), 24
  desligados por tamanhos, 5 sem tamanho na ficha, 3 para ver na foto. Roupa térmica e pijamas/pantufas ficam sem ligados
  (a app esconde-as). Portes reais em 25. Preços 15,24 € a 70,62 €. **Nota:** este nicho só rende quando a app deixar
  escolher o tamanho; e a regra da composição das fibras vale também para os têxteis que já estão à venda (ex. C4).
- **C8 acessorios-carro — APROVADO pelo Juiz (2.ª volta: capa 42FFEC64 desligada, cor por confirmar).** 37 produtos: 21 ligados,
  12 à espera de documento (9 têxteis sem composição das fibras, 2 capas de banco por causa dos airbags, 1 gel sem rótulo CLP),
  4 desligados por outro motivo (medidas, preço, cor). Portes reais em 32. Preços 16,00 € a 178,20 € (o de 178,20 € desligado).
  Limpeza só com 1 ligado até chegar a composição dos panos.
- **Produção (Claude.ai, 04/12 10:10):** C5, C6, C7 e C8 aplicados do commit 9773822, públicos, preço 2 x custo. Ao ver as fotos
  desligou 8 por marca/logótipo na foto (e2e_log 22222): 5 no desporto, 3 no carro. O repo foi acertado igual à produção
  (motivo "marca na foto"): ligados desporto 28, informática 33, roupa 7, carro 18. Regra nova no gerador, no ajudante e no Juiz.
- **C10 decoracao-iluminacao ("Decoração") — APROVADO pelo Juiz (3.ª volta: protetor de sofá desligado por composição em
  intervalos; cabeçalho acertado).** 40 produtos: 15 ligados, 11 à espera da composição das fibras, 14 desligados por outro
  motivo (11 por medidas, 3 por preço). Plantas e vasos sem ligados (a app esconde-a; as medidas dos vasos só vêm nas fotos).
  Portes reais em 38. Ligados de 20,24 € a 42,94 €. Sem iluminação (precisa de CE): o slug fica, o nome é só "Decoração".
  Pronto a aplicar no commit 2462f31, depois de a Claude.ai ver as fotos dos 15 ligados.
- **C11 viagem-bagagem ("Viagem e bagagem") — APROVADO pelo Juiz à 1.ª volta (commit 9af5304).** 39 produtos: 26 ligados,
  6 à espera da composição das fibras (máscaras e almofadas), 7 desligados por outro motivo (cor, quantidade, tipo de fecho,
  4 por preço). Portes reais nos 39. Preços 15,24 € a 50,64 €. Conforto em viagem só com 1 ligado. Ao ver as fotos: a
  necessaire 1757964654749429760 tem "letras" (pode ser monograma de marca), a etiqueta 1430742215432474624 e a capa F5B14197
  têm estampados por ver.
- **C12 bricolage — APROVADO pelo Juiz (2.ª volta: "X-ato" trocado por "cúter", estojo de 115 peças desligado por conteúdo por
  confirmar).** 17 produtos (arrumação de ferramentas ficou vazia e não entra): 9 ligados, 8 desligados (5 conteúdo por
  confirmar ou segurança, 3 por preço acima de 50 €). Portes reais nos 17. Ligados de 17,38 € a 40,24 €. **Nota para o Danilo
  (preço):** com a regra aprovada, as ferramentas ficam 2 a 5 vezes o preço de uma loja em Portugal (fita de 3 m a 18,42 €;
  numa loja 3 a 6 €). Não mexi na regra.
- **C15 bebe ("Bebé") — APROVADO pelo Juiz à 1.ª volta (commit 86dc1ca).** 37 produtos: só 6 ligados (2 bolsas de carrinho,
  2 packs de ganchos, 2 toalhas 100 % algodão), 17 à espera de documento (7 refeição em silicone: Reg. 1935/2004 / EN 14350;
  9 têxteis sem composição; 1 bolsa com urso: ver se é brinquedo, EN 71), 14 por outro motivo (medidas, material, preço).
  Refeição, cuidados e arrumação sem ligados (a app esconde-as). Ligados de 18,46 € a 29,68 €. Ao ver as fotos: raposa e
  dinossauros têm de ser estampado e não boneco; a toalha 27A5CEA4 só diz "com capuz" se a foto o mostrar; o estampado
  "cartoon" do 1380429215488413696 não pode ser personagem registada.
- **C13 jardim-exterior ("Jardim e exterior") — APROVADO pelo Juiz (05/12), público, pronto a aplicar.** 34 produtos:
  16 ligados (rega 1, ferramentas 7, vasos 1, aves 7), 1 à espera da composição, 17 por outro motivo. Portes reais da
  api_portes de 05/12 (33 reais, 1 estimado: a mangueira 1400650536222593024, variante sem opção até 20 dias). Ligados de
  14,88 € a 49,60 €. Com os portes reais 3 passaram dos 50 € e ficaram desligados («preço por confirmar»): regador
  1368365174125367296 (52,82 €), vaso comprido 1369589512036028416 (54,94 €), corta-ramos 1585093969111953408 (59,74 €).
  Notas internas acertadas depois do Juiz (14,96 € do vaso 400A1B88, 4 tesouras ligadas, 1 regador). Postgres 2x: 34|16|t.
  Fotos para a Claude.ai ver primeiro: tesoura 1414515508748881920 (a ficha diz «Teflon»; se a lâmina mostrar logótipo,
  desligar), marcas nas tesouras e comedouros, e a cor do 1427830944521392128.
- **C14 pequenos-eletrodomesticos ("Pequenos eletrodomésticos") — APROVADO pelo Juiz (05/12), ESCONDIDO, 0 ligados.**
  32 produtos (cozinha elétrica 12, café e leite 12, conforto em casa 8), todos desligados à espera do CE (LVD, EMC, RoHS);
  24 também da declaração Reg. (CE) 1935/2004, 4 recarregáveis do UN38.3, 3 aquece-pés da composição das fibras. publico=false.
  Variante de ficha europeia sempre que há US/UK/EU. Portes reais a sair da Alemanha em 23 (armazém UE, sem os 3 €, 3 a 8
  dias; 14 DHL, 9 GLS); 9 estimados (variante EU não é a 1.ª). Preços 28,34 € a 201,94 €: 19 passam de 50 € (portes GLS
  de 40 a 70 USD) e levam «preço por confirmar». 8 ficaram fora (marca Konka, meias aquecidas, sem ficha EU, ficha vazia ou
  incoerente, repetido). Refinador 7 → 8,5/10; Juiz aprovou com 4 notas pequenas, 3 já acertadas (aviso de lâminas no
  moinho 1727170296903372800, aviso de barra quente na máquina de vácuo, UN38.3 condicional no 1547155259099983872).
  A 4.ª fica: o texto do gerador diz que os 9 estimados são «porque a CJ não devolveu os portes desses»; na verdade a CJ
  devolveu os da 1.ª variante. Não mexi no gerador para não mudar ficheiros de nichos já aplicados. Antes de ligar algum:
  CE e documentos, stock da variante EU na Alemanha, portes da variante escolhida, registo de produtor REEE e de pilhas,
  e escolher 1 ou 2 de cada tipo repetido (4 batedores, 6 moinhos, 5 vaporizadores).
- **Produção (Claude.ai, 04/12 11:00, e2e_log 22253):** C10, C11, C12 e C15 aplicados do commit d4c2376, públicos. Ao ver as
  fotos desligou 3 (2 cadeados com o losango TSA/Travel Sentry, 1 fita «GIANTOP»). Repo igual à produção: ligados decoração 15,
  viagem 24, bricolage 8, bebé 6. Regra das fotos alargada (TSA e marcas de certificação). O C13 e o C14 estão nas linhas acima e abaixo.

## Fecho da missão (05/12/2026)
**Produção (Claude.ai, 05/12 08:05, e2e_log 22944):** C13 e C14 aplicados do commit 0b621ec (md5 conferido; ensaio 34/16
público e 32/0 escondido). Ao ver as fotos desligou a tesoura dourada 1395705459947737088 ('marca na foto': YINLONGDAO
YLD-B0407 na lâmina). A tesoura 1414515508748881920 não mostra logótipo e fica ligada. Repo atualizado igual à produção.

**Conferido no Supabase (SELECT, 05/12):** 16 nichos, 15 públicos e o C14 escondido. Ligados por nicho desta missão, iguais
ao repo: desporto 28 (12 à espera de documento), informática 33 (1), roupa 7 (9), carro 18 (12), decoração 15 (11),
viagem 24 (6), bricolage 8 (0), jardim 15 (1), pequenos eletrodomésticos 0 (32, escondido), bebé 6 (17). Brinquedos (C9)
6 ligados em 56, à espera de CE e EN 71.

**Fica para o Danilo decidir (não mexi):**
- Regra de preço: ferramentas, vasos e etiquetas baratos ficam 2 a 5 vezes o preço de uma loja física (quase tudo portes e
  direitos); no C14 os portes da Alemanha fazem 19 passar dos 50 €.
- C14: antes de ligar qualquer um, CE e documentos, stock da variante EU na Alemanha, portes da variante escolhida e
  registo de produtor REEE e de pilhas.
- C4 (acessorios-moda, já no ar): a regra da composição exata dos tecidos (Reg. (UE) 1007/2011) também o apanha.
- Os SQL só inserem: produto tirado do repo depois de aplicado tem de ser desligado à parte na produção.
- Texto do gerador sobre os portes estimados («a CJ não devolveu os portes desses») é impreciso quando a CJ devolveu os
  da 1.ª variante; ficou assim para não mudar ficheiros de nichos já aplicados.
- `/ctx doctor` e `/ctx stats` não existem na sessão na nuvem.
