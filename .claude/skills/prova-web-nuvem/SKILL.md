---
name: prova-web-nuvem
description: "Usar numa sessão da NUVEM (sem PC, sem emulador) para ver com os olhos a web publicada da Bora: abre app.boraguarda.com num navegador sem cabeça, toca nos botões pelo texto e tira capturas. Serve para a prova 'conferir na web' depois de publicar e para caminhos de visitante sem conta."
metadata:
  versao: 1.0
  criada: 2026-12-05
  criada_por: claude-code (missão nota-90-2026-12-05, Adendo 4 parte 2)
  tema: "Prova material na web quando o Controlo Remoto do PC não liga"
  execucoes: 1
  sucessos: 1
---

# Prova na web publicada, a partir da nuvem

## Quando usar
- A sessão corre na nuvem e é preciso provar algo na web (`https://app.boraguarda.com`): depois de
  publicar uma fase, ou para repetir o caminho de um cliente.
- Não serve para Android nem iPhone (isso continua `precisa-pc`), nem para pagar: nunca se paga
  aqui, nem se entra com contas de clientes reais.

## O que é preciso saber (cada linha custou uma tentativa falhada)
1. A rede do contentor só deixa passar os domínios da Bora e do Supabase. A app Flutter vai buscar o
   motor de desenho (CanvasKit) a `www.gstatic.com`, que está barrado: o ecrã fica em branco.
   Conserto: servir esses ficheiros a partir do Flutter local, que é a mesma versão
   (`/opt/fl/flutter/bin/cache/flutter_web_sdk/canvaskit/`). Confirmar primeiro que o número em
   `/opt/fl/flutter/bin/internal/engine.version` é o que aparece no endereço pedido pela página;
   se a web tiver sido publicada com outro Flutter, isto não funciona.
2. A app desenha tudo num só quadro: não há botões no HTML. Para tocar por texto liga-se a
   acessibilidade (clicar no `flt-semantics-placeholder`); a partir daí cada botão é um
   `flt-semantics` com o texto.
3. Só se consegue tocar no que está dentro do ecrã: o que está mais abaixo precisa de roda do rato
   primeiro (`tocarV` faz isso sozinho).
4. A primeira abertura demora: esperar ~18 s antes de procurar botões.
5. Firebase e Cloudflare Insights falham sempre aqui (rede); não é defeito da app. Ignorar esses
   erros no registo.

## Como fazer
```bash
cd .claude/skills/prova-web-nuvem
node exemplo_visitante.js "Batata gulosa" "Adicionar ao carrinho" "Ver carrinho" "Finalizar pedido"
```
- `navegador.js` dá: `abrir()`, `semantica(p)`, `textos(p)` (o que está escrito no ecrã),
  `tocar(p, texto)` e `tocarV(p, texto)` (este rola até encontrar). Um passo começado por `=` pede
  o texto exato.
- Depois de cada passo imprime os textos do ecrã e grava `pN.png`. LER a captura (ferramenta Read)
  antes de dizer que passou: foi assim que se viu a barra "Entrar ou criar conta" em branco
  (achado-27 de 05/12/2026), que os textos sozinhos escondiam.
- Capturas de prova vão para `.claude/.ai/provas/<missão>/` e a linha no `e2e_log` diz o caminho
  feito, os valores vistos e onde estão as capturas.

## Prova de que funcionou
A captura final mostra o ecrã esperado e os textos impressos têm a frase procurada. Sem as duas
coisas, não é prova.
