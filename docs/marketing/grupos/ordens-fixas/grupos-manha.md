[MODELO: OPUS]

ORDEM FIXA — GRUPOS DA MANHÃ (dispara às 09:30, Agendador de Tarefas do Windows)

Lê primeiro `C:\BoraLocal\projetosflutter\bora_app\orquestracao\ordens-fixas\_COMUM.md`.
Tudo o que lá está manda sobre esta ordem (sobretudo "ROTAÇÃO MEDIDA E TECTO DE 10", 04/12).
Decide sozinho, não perguntes nada a ninguém.

O QUE TENS DE FAZER, POR ESTA ORDEM:

0. PERFIL. Troca o Facebook do Chrome 5b260cdd para a página "Bora App Guarda" (menu da conta).

1. PENDENTES DE ONTEM E DE ANTES.
   `grupos_rotacao.py estado` lista os grupos com `PENDENTE desde`. Abre cada um como página
   (`/groups/<id>/my_pending_content` e `/my_declined_content`) e grava
   `grupos_rotacao.py resultado --grupo <id> --como aprovada` (já visível no grupo) ou `--como recusada`.
   Uma linha no `e2e_log` (fluxo `redes-grupos-auto`, passo `pendentes-conferidas-<data>`) com o que mudou, por nome.

2. ATÉ QUATRO PUBLICAÇÕES EM GRUPOS (tecto do dia 10; manhã até 4).
   Para cada uma: SELECT da regra 1 → `grupos_rotacao.py proximo --feitas-hoje N --ultima HH:MM` → publica
   no grupo que ele der, com a peça que ele der → verifica se está NO AR → `grupos_rotacao.py resultado` →
   linha no `e2e_log` (passo `grupo-<id>`, estado `ok` só se estiver visível, `pendente` se estiver no admin).
   Se o `proximo` disser `publicar:false`, regista o motivo e passa ao ponto 3.

3. CINCO PEDIDOS DE ADESÃO A GRUPOS NOVOS, COMO PÁGINA.
   Procura no Facebook grupos do CONCELHO DA GUARDA: comércio, vendas, compra e venda, negócios, comunidade,
   emprego e freguesias (Gonçalo, Vila Cortês do Mondego, Famalicão, Pera do Moço, Vale de Estrela, Arrifana,
   Pêro Soares, Maçainhas, Jarmelo, Aldeia Viçosa, Alvendre; Valhelhas não — fica a 30 km).
   REGRA SÓ-GUARDA: nada de grupos de várias cidades nem de região. Passa nome e descrição pelo
   `grupos_filtro_guarda.py` (ver `_COMUM.md`); só segue com `OK`. Abre cada um a olho: é da zona, tem gente
   viva, as regras não proíbem divulgação de negócios, aceita páginas. Pede a adesão COMO PÁGINA.
   Responde às perguntas com verdade e em PT-PT ("Somos o Bora, uma app de entregas da Guarda").
   Acrescenta cada grupo novo a `/opt/data/social/grupos-estado.json` com `id` (slug), `lista: "bora"`,
   `joined` (true só se entrou logo), `allows_posting: null`, `publicacao: {"estado": "por_medir"}` e uma nota.

4. COMENTÁRIOS DE ONTEM.
   Abre as publicações de ontem (`registo.json` e `e2e_log`) e responde a quem comentou, como página. Tom humano,
   curto, PT-PT, sem voltar a pôr o link. Preço: só a verdade das regras de negócio.

5. FECHO.
   Volta a pôr o perfil "Danilo Silva" e confirma no feed. Uma linha no `e2e_log` por cada coisa feita e um resumo
   de três linhas em `/opt/data/social/log.md` com o prefixo `grupos-manha:`: quantas NO AR e quantas PENDENTES,
   por nome. Se não publicaste nada, diz porquê — nunca fiques calado.
