# Catálogo não-parceiro

Skill do agente mercados. Fontes: bora-numa-pagina, 03-regras-de-negocio.md, erros-aprendidos (09/11, 02/11, 06/12, 18/11, 14/09/2026), livro-areas-precos-catalogo-nao-parceiro.

## Quem é não-parceiro
Todos os mercados e os restaurantes sem acordo (McDonald's, Burger King, KFC). Lidl e Mercadona: fora, desligados, não aparecem ao cliente (14/09/2026).

## O que se vê numa revisão
1. Produto sem foto: esconder (pode fazer-se sozinho, sem mexer em preços). Foto real nunca se troca por inventada.
2. Produto sem preço ou com preço absurdo: listar com id e fonte; não mudar.
3. Repetidos (mesmo nome normalizado na mesma loja): fica o mais completo, os outros ficam indisponíveis. Nunca apagar.
4. Categoria errada: corrigir (22 categorias canónicas; a skill de mapeamento só corre por fases com dry-run e aprovação).
5. Produto ao quilo marcado por unidade: ver `peso-variavel.md`.
6. Bebidas em lata ou garrafa de plástico: ver `deposito-volta.md`.

## Regras do Danilo para o catálogo
- No catálogo do Bora só fica o que existe na loja; troca ou sugestão de produto de cadeia só depois de confirmar no Glovo da Guarda ou Uber Eats (09/11/2026).
- Nunca mostrar telefone da loja não-parceira na app (06/12/2026).
- Remédios (com ou sem receita) só pela farmácia parceira; se não estiver no catálogo, o cliente usa "Não encontra o produto? Peça aqui" na loja da Farmácia da Sé; em qualquer produto, propor primeiro a loja parceira (18/11/2026).
- Menu com opções: o "+" abre a ficha em todas as lojas (regra-menu-opcoes).
- Crawlers só trazem categorias estáveis, nunca "ofertas da semana" nem sazonais.
- Marcar produtos por regra de nomes exige rever por amostra o que ficou de fora (fruta, legumes, talho, peixaria, padaria, charcutaria ao corte) antes de dar por feito (31/10 e 02/11/2026).

## Ferramentas
SELECT em `products`, `order_receipts_v2`; skills `catalogo-visual`, `dedupe-market-products`, `category-mapper-v2` do repo (a `weekly-market-prices` foi arquivada a 27/12: preços pela `regra-unica-precos.md`), chamadas pelo Emerson ou pela Claude.ai. Tu preparas a lista; escrever em massa pede ordem.

## Escalas
Preço a mudar → `PRECISA DO AUTORIZO`. Código ou ecrã errado → Claude.ai (e2e_log precisa-claude-ai). Nada fica "anotado para depois": erro achado é reportado na hora.
