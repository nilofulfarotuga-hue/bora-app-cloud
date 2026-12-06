# Procedimento por nicho (API oficial da CJ → SQL + LISTA)

Os dados vêm de `public.cj_recolha` (escreve a Edge Function `cj-api` da Claude.ai). Daqui só se lê (SELECT).

## Fase A — escolher os pids (depois de `api_lista`)
Para cada nicho, por subcategoria (tabela abaixo), escolher **12 a 14 pids** entre os itens `api_lista` dos termos dessa
subcategoria. Ficam 8 a 12 no fim, depois dos cortes da fase B.
- Ordem: primeiro os com stock num armazém da UE (`verifiedWarehouse`/`warehouseInventoryNum` por país, se vier); depois
  os de maior `listedNum`.
- O `nameEn` tem de bater com o termo (ex.: "yoga block" não é um saco de arrumação).
- Fora: marcas e cópias (no nome ou na foto `bigImage`), tudo o que está nos EXCLUÍDOS da caixa 90, e para crianças pequenas
  (exceto o nicho bebé, só não críticos).
- Sem repetidos entre subcategorias nem entre nichos (comparar também com os 278 já em `loja_online_produtos` e com o C9).
- Grava-se `{slug: [pids]}` na página do livro `cj-pids-escolhidos` e em `cj-pids-escolhidos.json` neste diretório.
- Orçamento da API (1000 pedidos/dia): 10 nichos x ~65 pids = ~650 fichas + ~650 portes, por isso não cabe num dia só. Vai
  por ordem (C5 primeiro). Se for preciso poupar, os portes pedem-se só para a variante escolhida.

## Fase B — montar (depois de `api_ficha` e `api_portes`)
1. Para cada pid escolhido: escolher a **variante** (`variantes[]`): a de stock na UE se houver; senão a mais neutra (cor
   básica, tamanho médio, 1 unidade). SKU, preço, peso e foto são os dessa variante (`img` da variante primeiro, depois `imgs`).
2. País: UE se a variante tiver stock (`stock [[pais, total, verificado]]`) num país da UE; senão CN; senão sai.
3. Portes: `api_portes` com o `vid` da variante e `de` = país escolhido → a opção mais barata `[metodo, usd, dias]`. Sem
   portes → fica `portes` vazio e o gerador usa a estimativa (e a LISTA diz isso).
4. Escrever em PT-PT: `titulo` (curto, com cor/quantidade da variante) e `descricao` (2 a 4 frases: o que é, medidas,
   quantidade, material "segundo o fornecedor" só se a ficha o disser, avisos). O gerador acrescenta a frase do armazém e
   dos dias. Sem marcas, sem promessas de saúde, sem "prata", "ouro" ou "couro" sem prova.
5. Desligar (`ativo=false` + `motivo_desligado`) o que precisa de papel antes de vender: tudo o que é elétrico ou a pilha
   (CE + RoHS + declaração de conformidade; pilhas Reg. UE 2023/1542), contacto com alimentos sem declaração Reg. 1935/2004,
   EPI e brinquedos (CE + EN 71). O nicho 14 é só armazém UE e com documentação, por isso entra todo desligado até haver os papéis.
6. Montar o JSON de entrada (formato abaixo), correr `python3 -I gerar_nicho.py entrada.json .`, validar no Postgres
   local duas vezes (`_esquema_loja_online.sql`; a 2.ª vez tem de inserir 0), e depois o Juiz e o Refinador de contexto limpo.

JSON de entrada:
```json
{"numero": 5, "cambio": 0.95, "nicho": {"slug": "desporto-fitness", "nome": "Desporto e fitness", "ordem": 70},
 "subcategorias": [{"slug": "bandas-elasticas", "nome": "Bandas elásticas", "ordem": 10}],
 "cabecalho": ["ESCOLHA: ...", "FORA: ...", "DESLIGADOS: ..."],
 "lista_intro": [], "lista_fim": ["## Antes de abrir", "..."],
 "produtos": [{"id": "<pid>", "sku": "<sku da variante>", "sub": "bandas-elasticas", "titulo": "...", "descricao": "...",
   "imagens": ["https://..."], "preco_usd": 1.23, "peso_g": 80, "listed": 500, "pais": "CN", "stock": 1000,
   "portes": {"usd": 4.9, "metodo": "CJPacket Ordinary", "dias": "8-18"}, "ativo": true, "motivo_desligado": null,
   "extra_lista": "variante: Verde, 5 peças"}]}
```

## Público ou escondido (ordem do Danilo, 04/12/2026 09:17, pela Claude.ai)
Cada nicho nasce PÚBLICO (`publico=true` no SQL; é o padrão do `gerar_nicho.py`). Exceção: o C14 fica escondido
(`"publico": false` na entrada) enquanto não tiver nenhum produto ligado. O que precisa de certificado obrigatório entra
desligado. O relatório de cada nicho diz quantos ficaram ligados e quantos à espera de certificado.

## Nichos e subcategorias (ordem do nicho = 10 x (n + 2); o C9 brinquedos fica com 60)
| C | slug | ordem | subcategorias (slug) |
|---|---|---|---|
| 5 | desporto-fitness | 70 | bandas-elasticas, ioga-pilates, treino-casa (inclui cordas de saltar: a CJ só deu 4 boas), garrafas-desporto, bolsas-desporto |
| 6 | informatica-escritorio | 80 | suportes, tapetes-secretaria, organizacao, capas-protecao (sem hubs, ratos nem teclados: são elétricos) |
| 7 | roupa-basica-inverno | 90 | leggings, meias, roupa-termica, gorros-luvas, pijamas-pantufas |
| 8 | acessorios-carro | 100 | organizacao-carro, conforto-carro, limpeza-carro, inverno-sol |
| 10 | decoracao-iluminacao | 120 | molduras-quadros, paredes-prateleiras, plantas-vasos, texteis-decor (sem iluminação: precisa de CE) |
| 11 | viagem-bagagem | 130 | organizacao-mala, conforto-viagem, seguranca-mala, arrumacao-viagem (sem adaptadores: elétricos) |
| 12 | bricolage | 140 | chaves-ferramentas, medicao, arrumacao-ferramentas (vazia: a CJ só trouxe lixo; sem iluminação nem EPI) |
| 13 | jardim-exterior | 150 | rega, ferramentas, vasos, aves (sem luzes solares: CE; sem luvas: EPI) |
| 14 | pequenos-eletrodomesticos | 160 | cozinha-eletrica, cafe-leite, conforto-casa (por escolher: tudo precisa de CE) |
| 15 | bebe | 170 | refeicao-silicone, passeio, banho, cuidados, arrumacao-bebe |

Mapa termo → subcategoria: ver `TERMOS.json` (os termos estão pela ordem destas subcategorias).

## Fotos com marca (Claude.ai, 04/12 10:10)
Foto com marca, logótipo de carro ou embalagens de marca ao fundo fica fora ou desligada (motivo "marca na foto"). A Claude.ai
vê as fotos dos ligados antes de aplicar cada nicho (daqui a CJ dá 403). Na 1.ª aplicação (C5 a C8, commit 9773822) desligou
8 por isto (e2e_log 22222): 5 no desporto e 3 no carro; o repo foi acertado para ficar igual à produção. O Juiz verifica que
nenhum produto com essa marcação está ligado e que nenhum texto fala de marca ou logótipo de terceiros.
Na 2.ª aplicação (C10, C11, C12, C15, commit d4c2376, e2e_log 22253) desligou mais 3: os 2 cadeados da viagem (losango
TSA/Travel Sentry) e a fita de 3 m da bricolage («GIANTOP»). Regra alargada: cadeados TSA e qualquer marca de certificação
desenhada na foto ficam fora ou desligados.
