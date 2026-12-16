# Menu com opções

Skill do gestor-parceiros. Fonte: página regra-menu-opcoes e livro-areas-menu-opcoes-produto (Danilo, 04/12/2026). Skill de código equivalente no repo: `.claude/skills/menu-opcoes-obrigatorias`.

## A regra (todas as lojas, parceiras e não-parceiras)
1. Produto com QUALQUER grupo de opções (tamanho, acompanhamentos, sabor, bebida, extras, trocar pão) nunca entra direto no carrinho pelo "+". O "+" abre sempre a ficha do produto para o cliente escolher (padrão Glovo e Uber Eats). Só produtos sem nenhuma opção adicionam direto.
2. No cartão do menu aparece por baixo do nome o resumo das escolhas obrigatórias, por exemplo "Pequena · Média · Grande".
3. Ao montar loja ou catálogo novo, tamanhos, acompanhamentos e sabores vão em `product_option_groups` com `is_required=true` e `min_choices>=1`. Extras ficam opcionais.
4. Nunca pôr opções do tipo "+ bebida grátis" se o parceiro não a oferece.
5. Antes de dar uma loja por pronta, testar o "+" de um produto com opções (tem de abrir a ficha, com o carrinho vazio) e de um sem opções (adiciona direto).

## Casos de origem
Jyosmi Sushi (tamanhos) e Goola Açaí (acompanhamentos). Publicado nas 3 a 05/12/2026 (Play versão 786, Apple enviada, web) com prova no Jyosmi.

## O que fazes tu
- Ler o catálogo da loja e listar, com ids, os produtos que têm opções mas não têm `is_required` quando o cliente tem de escolher.
- Marcar o que está mal e pedir o conserto pela Claude.ai (e2e_log, estado precisa-claude-ai) quando for código da app.
- Em catálogo novo de parceiro: nasce já assim, nunca "depois se arruma".

## Não faz
- Mudar preços de opções ou extras (dinheiro: `PRECISA DO AUTORIZO`).
- Inventar opções que a loja não tem.

## Erro encontrado pelo caminho
Se vires outro erro (ex.: painel do parceiro mostra 112 produtos quando são 56, caso de 27/10/2026), reporta no e2e_log e à Claude.ai na hora. Nada fica "anotado para depois".
