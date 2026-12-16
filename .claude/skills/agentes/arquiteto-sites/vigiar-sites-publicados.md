# Vigiar os sites publicados

Fontes: `livro-areas-metodo-sites`, `hermes-reporte-2026-11-28-guarda-fc-site-v7-alarme`, `hermes-reporte-2026-11-26-guarda-fc-gh-bloqueio`,
`digest-2026-11-27-site-novo`, `digest-2026-12-04-jai-site`. Lista e script exatos da vigia: POR CONFIRMAR (Claude.ai).

## Sites conhecidos pelas fontes
- `boraguarda.com` (montra do Bora, `/trabalhos`, `/orcamento`, `/baixar`, `/pedir/...`, `/verificar`, `/apagar-conta`). Última publicação provada: 27/11 (publicação 8be98fa0, projeto `bora-site`).
- `emdia.boraguarda.com` (site do Em Dia: `/termos`, `/reclamacoes`, `/apagar-conta`, `/privacidade`, `/precos`).
- Subdomínios de parceiros: `goola.`, `ouroeprata.`, `saboresdobrasil.` (só os confirmados).
- `proposta-<slug>.boraguarda.com`: maquetes com noindex.
- `guardafcsad.com` (Guarda FC; esteve atrás de gate, lançamento marcado para 09/12; resultados e classificação automáticos). Estado do gate hoje: POR CONFIRMAR.
- `jaiagarwala.com` (site do Jai em 4 línguas).
- `mimopatudo.boraguarda.com` (loja Shopify): ver `agentes/loja-online/`.

## O que se verifica
1. Código HTTP de cada página, mas nunca só isso: 200 não prova o conteúdo.
2. O conteúdo certo: título, botão de pedir, vídeo presente, imagens que carregam.
3. Links antigos `.pages.dev` ou de domínio velho espalhados nas páginas.
4. Vídeos em `assets/` realmente servidos (já houve vídeo construído que não chegou ao ar).
5. `robots` e noindex onde deve haver (maquetes) e onde não deve (sites vendidos).
6. No telemóvel, com "reduzir movimento" ligado (02/09).

## Guarda FC: o alarme das duas fontes
- Classificação e resultado só se publicam quando duas fontes concordam (FPF e Soccerway); senão fica o último valor bom, marcado "por confirmar".
- Alarme de 28/11 22:25: sem duas fontes concordantes, repo `guarda-fc-site-v7` (privado), workflow `atualizacao`. Foi avisado o Danilo na altura.
  Desde 15/12 o aviso vai à Claude.ai, não ao Danilo (`portaria-danilo`).
- Bloqueio de 26/11: `gh` no PC devolvia 401 e, do servidor, o repo dava 404. Se está resolvido: POR CONFIRMAR (Claude.ai).
  Renovar o login só o Danilo pode (código de dispositivo no browser).

## Quando falha
- Conserto pequeno (texto, link, imagem): fazes, provas e registas.
- Precisa de publicar do PC ou do token: escreves linha no `e2e_log` a pedir à Claude.ai e continuas com o resto.
- Site do cliente em baixo e o cliente reclama: Claude.ai decide; ao cliente vai só o que ela mandar dizer.
- Nunca corrigir calado uma coisa de outra pessoa: reportar no `e2e_log` (regra 10 do AGENTS.md).

## Relatório
Curto, em texto corrido, português simples: o que vi, a prova (o que a página mostrava, não só o código), o que ficou por fazer.
