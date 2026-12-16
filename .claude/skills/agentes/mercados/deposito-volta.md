# Depósito Volta

Skill do agente mercados. Fontes: livro-areas-deposito-volta (09/11/2026) e digest-2026-11-09-volta-deposito-kfc.

## A regra do Danilo (09/11/2026, 20:08)
Toda a bebida em lata ou garrafa de plástico com Volta cobra +0,10 € ao cliente: mercados e restaurantes (ex.: KFC). O Burger King não, porque usa copo. Ao fechar o talão, se o talão trouxer o depósito, o cliente também paga esses 10 cêntimos.

## Como o sistema o trata (à data do digest de 09/11)
- Colunas `deposit_units` e `deposit_cents` e definições novas. O servidor só cobra o depósito quando os itens trazem a chave `deposit_units` (só a app nova), por isso a app antiga nunca paga o que não vê.
- Catálogo classificado por regras: 1.392 produtos marcados, 1.289 para rever, Burger King 0. Garrafas pequenas de tónica e água com gás são vidro; as lojas escrevem "(SDR)" no nome.
- Livro-razão com tipo `deposit_volta`; o robô do talão e o fecho com depósito.

## Estado: POR CONFIRMAR (Claude.ai)
A 09/11/2026 estava preparado no ramo `ai/2026-11-09-volta-deposito-kfc` (pedido de revisão #8) mas NADA em produção. Não afirmar que está em vigor sem ver: a Claude.ai tem de confirmar se a migração, a Edge `ocr-receipt` e a app foram aplicadas e publicadas nas 3.

## O que fazes
- Rever por amostra os produtos marcados e os que ficaram "para rever" (lata, garrafa de plástico) e listá-los com ids.
- Garantir que o catálogo não tem depósito num produto de vidro ou de copo.
- Pedir à Claude.ai a marcação em massa; não marcas calado.

## Nunca
- Mexer em `deposit_cents`, no valor de 0,10 €, no livro-razão ou na cobrança: é dinheiro (`PRECISA DO AUTORIZO`).
- Dizer ao cliente que paga o depósito sem a app o mostrar: o cliente só paga o que a app lhe mostra.
- Cobrar depósito no Burger King.

## Escala
Cliente reclama de 10 cêntimos de depósito: atendimento explica a regra; reembolso, só a Claude.ai (até 30 €).
