# Fase B por nicho — instruções para o ajudante (montar a entrada de um nicho)

Pasta: `docs/propostas/loja-online-2026-12-03/` (corre os comandos daqui). Supabase `ojykpzwqrtusfeakzrna`: **só SELECT**
(ferramenta `mcp__Supabase__execute_sql`); nunca INSERT/UPDATE/DELETE. Não faças git. Só escreves `fase-b/<slug>.entrada.json`.

## Passos
1. Os pids do nicho e a subcategoria de cada um estão em `cj-pids-subcategorias.json` (`{slug: {sub: [pids]}}`). Os nomes em
   inglês, Lists e notas da escolha estão em `fase-a/<slug>.json`.
2. Lê as fichas por lotes de 20: `python3 -I fase_b.py fichas <slug> 0 20`, depois `... 20 20`, `... 40 20` e corre cada SQL
   impresso no Supabase. Cada linha tem pid, nome, listed, material, categoria, `texto` (descrição da CJ sem HTML, 700
   caracteres) e `variantes` = `[[índice, chave, preco_usd, peso_g], ...]`.
3. Para cada pid decide:
   - **variante**: por defeito a **índice 0** (os portes para Portugal da CJ vêm para a 1.ª variante). Só escolhe outra se a
     0 for má para vender sozinha (peça solta, acessório, tamanho extremo, conjunto gigante, cor estranha); prefere cor básica,
     tamanho médio, 1 unidade ou o conjunto normal. Se não for a 0, escreve no `extra_lista` "(não é a 1.ª variante: portes
     por estimativa)".
   - **sai** (não entra no ficheiro) se a ficha mostrar: marca ou cópia de marca; elétrico, LED, a pilha ou bateria; EPI ou
     "proteção" certificada; dispositivo médico ou promessa de saúde; não bate com a subcategoria; ficha vazia. Regra da
     Claude.ai de 04/12: sem marcas nem produtos que precisem de certificado.
   - **desligado** (`ativo: false` + `motivo_desligado` curto) nos casos que a ordem do nicho disser (ex.: garrafas e
     loiça de bebé até haver declaração Reg. 1935/2004; roupa com tamanhos, porque a app só vende 1 SKU por produto).
   - Fica 8 a 12 por subcategoria. Se ficarem menos de 8 numa, não inventes: diz no relatório.
4. Corre `python3 -I fase_b.py mecanico <slug> <pid>=<índice> <pid>=<índice> ...` (podes partir em 2 ou 3 chamadas) e o
   SQL impresso no Supabase. Devolve `id, vid, sku, preco_usd, peso_g, listed, imagens` de cada um: **copia estes campos tal e
   qual** para a entrada (nunca os escrevas de cabeça).
5. Escreve os textos em **português de Portugal** (telemóvel, ecrã, utilizar, casa de banho, fato de treino; nunca PT-BR):
   - `titulo`: curto (até ~60 caracteres), diz o que é + cor/quantidade da variante. Ex.: "Kit de manicura de 7 peças preto e vermelho".
   - `descricao`: 2 a 4 frases: o que é, medidas, quantidade, cor; material com "segundo o fornecedor" só se a ficha o disser;
     avisos quando façam falta (peças pequenas, lâminas, não é brinquedo). Sem marcas, sem promessas de saúde ou de
     emagrecer, sem "prata", "ouro", "couro" ou "à prova de água" sem prova. **Não** escrevas a frase do armazém nem os dias
     de envio: o gerador acrescenta-a. Estilo dos nichos que já estão no ar:
     "Fitas ajustáveis para fechar sacos de comida e de snacks, com argola para pendurar. Cores sortidas, pack de 10."
   - `extra_lista`: "variante: <chave da CJ>" (+ a nota se não for a 0, + alertas para quem rever).
6. **Público:** por ordem do Danilo (04/12, 09:17) cada nicho nasce PÚBLICO: não ponhas `publico` (o gerador usa true).
   Só o C14 leva `"publico": false` (escondido enquanto não tiver nenhum ligado). A app só mostra produtos ligados e
   esconde as subcategorias sem nenhum ligado. O que precisa de certificado obrigatório continua a entrar desligado.
   Campos fixos por agora: `"pais": "CN"`, `"stock": null`, `"portes": null` (os portes reais chegam depois e entram com
   `fase_b.py portes`). Não mexas em `cambio` (0.95).
7. Escreve `fase-b/<slug>.entrada.json` no formato de `PROCEDIMENTO.md` (com `vid` em cada produto), com `numero`, `cambio`,
   `nicho`, `subcategorias` (slug, nome PT-PT, ordem 10, 20, 30...), `cabecalho` (linhas ESCOLHA / FORA / DESLIGADOS /
   PORTES: "estimativa até chegarem os da api_portes" / ARMAZÉM: "a ficha não traz stock por país; fica China até os portes
   dizerem de onde sai"), `lista_intro` [], `lista_fim` (secção "## Antes de abrir" com o que falta ver).
8. Prova: `python3 -I fase_b.py verificar fase-b/<slug>.entrada.json` e corre o SQL: tem de dar `iguais = total` e
   `diferentes = null`. Se não der, corrige a cópia e repete.
9. Prova local: `python3 -I gerar_nicho.py fase-b/<slug>.entrada.json /tmp/claude-0/s/493532217136/scratchpad/t` tem de
   correr sem erro (não escrevas os .sql na pasta do ramo; isso é comigo).

10. **Portes reais** (quando já há `api_portes` do nicho; regra da Claude.ai de 04/12 09:33: sai sempre da China, o método
   mais barato que chega em 20 dias ou menos): `python3 -I fase_b.py portes_sql <slug>` → corre o SQL → escreve o objeto
   `portes` TAL E QUAL em `fase-b/<slug>.portes.json` → `python3 -I fase_b.py portes_md5 fase-b/<slug>.portes.json` tem
   de dar o mesmo md5 → `python3 -I fase_b.py portes fase-b/<slug>.entrada.json fase-b/<slug>.portes.json`. Só os produtos
   com a 1.ª variante recebem o porte real; os outros ficam com a estimativa.
11. Têxteis (Reg. (UE) 1007/2011): um têxtil só fica ligado se a ficha der a composição das fibras e a descrição a disser
   ("segundo o fornecedor"); sem ela, desligado com "falta a composição das fibras (Reg. (UE) 1007/2011): pedir ao fornecedor".
   Químicos/líquidos que venham no produto (óleos, géis, sprays, perfumes): desligado com "falta rótulo CLP / ficha de segurança".

## Relatório (curto, em português)
Quantos por subcategoria (total/desligados), o que saiu e porquê, variantes que não são a 0, resultado do `verificar`, e
alertas (fotos com marca, tamanhos, dúvidas de certificado).
12. **Fotos com marca** (regra da Claude.ai, 04/12 10:10): foto com marca, logótipo de carro ou embalagens de marca ao fundo
   fica fora ou desligada com o motivo "marca na foto". Daqui as fotos não abrem (403), por isso a Claude.ai vê as fotos dos
   ligados antes de aplicar cada nicho; se a ficha ou o nome já falarem de marca, logótipo ou modelo de carro, desliga logo.
   O `gerar_nicho.py` recusa um produto marcado "marca na foto" que esteja ligado e põe a regra no SQL e na LISTA.
13. **Composição com mais de uma fibra** (Juiz, 04/12): o Reg. (UE) 1007/2011 (art. 9.º) pede a percentagem exata de cada fibra,
   por ordem decrescente. Intervalos ("40-45 %") ou fibras sem percentagens ("poliéster e poliuretano") = desligado com
   "composição incompleta / em intervalos: pedir as percentagens exatas".
   Acrescento da Claude.ai (04/12 11:00): também ficam fora ou desligados os cadeados com o losango TSA/Travel Sentry e
   qualquer marca de certificação desenhada na foto ou referida na ficha (CE, TÜV, GS, FDA…): não se pode provar.
