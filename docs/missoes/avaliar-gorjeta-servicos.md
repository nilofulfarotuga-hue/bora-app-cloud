# Avaliar e gorjeta na Lavagem, Limpeza e Casa — progresso

Missão `avaliar-gorjeta-servicos-2026-12-25`. Ramo `ai/2026-12-25-avaliar-gorjeta-servicos-2`,
pasta `C:/BoraLocal/wt-avaliar-gorjeta`.

## Escrito e provado em base local (nada disto está ainda em produção)
- Etapa 1: ecrã comum `avaliar_servico_screen.dart`, botão "Avaliar" no topo dos três
  acompanhamentos, cartão "Por avaliar" e histórico no separador Pedidos, toque no aviso abre as
  estrelas, lavagem e Casa com hora marcada nas Reservas. SQL `20261225150000_avaliar_servicos.sql`.
- Etapa 2: gorjeta nas três. SQL `20261225160000_gorjeta_servicos.sql`, `charge-tip` com
  `servicos.ts`, seletor e escolha cartão/MB WAY no ecrã de avaliar.
- Etapa 3: painel "Avaliações dos serviços" (notas, comentários, gorjetas, horas do lembrete e do
  fecho), categoria na lista das gorjetas, marcações avaliáveis no mesmo ecrã.
  SQL `20261225170000_avaliacoes_marcacoes_e_painel.sql`.

## Provas
- `node supabase/tests/avaliar_servicos_prova.mjs <pglite>` e
  `node supabase/tests/gorjeta_servicos_prova.mjs <pglite>` (PGlite 0.2.17): tudo verde. A segunda
  corre sobre cópia exata das funções de acerto de produção (`supabase/tests/base/`); tirar o
  filtro por categoria faz a gorjeta contar a dobrar e a prova falha.
- Revisão por outro agente encontrou 5 falhas (gorjeta recusada ficava presa, reembolso na Casa,
  "Recalcular" da lavagem, semana da mudança da hora, gorjeta perdida se a resposta da nota falhar).
  Corrigidas; repor cada erro do servidor faz a prova falhar.
- `charge-tip`: `deno check` e 11 testes, com Stripe e base simuladas. Correr numa cópia de
  `supabase/functions` fora do repo (o `package.json` daqui baralha o Deno).

## Ordem para pôr no ar
1. As três migrações, por ordem (150000, 160000, 170000).
2. `charge-tip` (index.ts, servicos.ts e `_shared`). Antes dela a app nova não cobra nos serviços.
3. App nas 3 (Play, App Store, web) e painel.

## Decisões
- Na Casa avalia-se logo que o trabalho acaba: avaliar confirma. Antes só depois de confirmar.
- O fecho sozinho da lavagem só apanha as entregues depois de 25/12 14:30: a da cliente que está à
  espera não é fechada nem lembrada por nós.
- Equipa de limpeza: uma linha no histórico (vaga 1), como já era; a gorjeta vai para a profissional
  dessa vaga.
- Gorjeta conta na semana em que é paga. Semana só com gorjeta também dá acerto.
- Serviço pago com cartão: usa-se o mesmo cartão. MB WAY ou dinheiro com gorjeta a cartão: folha da Stripe.
- Marcações sem gorjeta: nenhuma das 4 casas tem IBAN nem conta Stripe com pagamentos ligados.
- `casa_lembrete_confirmar_horas` fica em 6 h; muda-se no painel.

## Visto pelo caminho, não corrigido
- O acerto automático da lavagem não exclui pedidos de teste (o botão "Recalcular" do painel exclui).
- Acertos já pagos não mudam (trava `_acerto_pago_congelado`): gorjeta reembolsada depois de o
  profissional ter recebido não é descontada sozinha; o admin decide.
- Nas entregas e corridas, uma gorjeta por MB WAY recusada ou largada a meio continua a impedir nova
  tentativa. Corrigido só nos serviços, que são o âmbito da missão.
- `avaliar_marcacao` existia no servidor mas a app nunca a chamava.
