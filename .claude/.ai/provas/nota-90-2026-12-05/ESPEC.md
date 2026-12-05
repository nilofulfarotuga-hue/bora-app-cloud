# ESPEC — missão nota-90-2026-12-05

> Cada sessão nova lê isto PRIMEIRO e acrescenta decisões no fim, com data. Não se reescreve o que
> já cá está. Prompt da missão: `PROMPT_nota90_2026-12-05.md` (raiz, commit c3e1035).
> Rasto: `e2e_log`, `fluxo = 'nota-90-2026-12-05'`.

## 1. Objetivo
Levar o Bora de 66 para pelo menos 90 na grelha da página `paridade-nota-2026-12-05` do livro
(Glovo 88, iFood 92, Uber Eats 94, DoorDash 96), com: o que falta face aos quatro grandes, sete
coisas que nenhum deles tem, um desenho novo com personalidade, e tudo publicado nas 3 (Play,
App Store, web) mais o site boraguarda.com e o painel admin.

## 2. Quem usa
- Cliente da Guarda (app e web), incluindo quem não usa app (telefone) e estudantes em inglês.
- Estafeta (Android sobretudo; Samsung A35/A36/A37 com pouca memória).
- Parceiro (restaurante, loja, farmácia): o painel dele é a porta dos clientes.
- Danilo no painel admin (PT-BR): vê, liga/desliga, configura, exporta, audita tudo.

## 3. Fronteiras (o que NÃO se toca)
- TVDE: fechado e arquivado. Não se toca, não aparece.
- Fotos reais de produtos: espelhar é copiar o ficheiro que a origem serve; nunca redesenhar nem
  retocar. Nas fotos da Glovo guarda-se a versão mais leve que a própria Glovo serve (lado até
  800 px, como pede o Bloco 2 do prompt), não o ficheiro maior.
- VPS srv1786862: nada de fotos, ficheiros grandes ou trabalho pesado. Fotos no Supabase Storage.
- WhatsApp: nunca pela fila `whatsapp_saida`.
- Ramo `ai/2026-12-05-parceiros-fidelidade-relatorio` (pedido de revisão 101) é de outra sessão.
  Enquanto não estiver juntado, não se mexe em: `partner_dashboard_screen.dart`, `cart_screen.dart`,
  `payment_method_screen.dart`, `cart_store.dart`, `restaurant_menu_screen.dart`,
  `order_tracking_screen.dart`, `_create_order_core`, `quote_order_pricing`,
  `compute_partner_weekly_settlement`. (O 101 mexe também em `lib/l10n/strings_en.dart` e
  `admin_menu_registry.dart`: aí só se acrescenta no fim, para a junção não chocar.)
- Produção: nada de UPDATE/INSERT/DELETE direto em `orders`, `drivers`, carteiras, `ledger_entries`,
  `bora_tokens`, `payouts`, `platform_settings` financeiros. Só funções oficiais (`ops_*`, `admin_*`).
- Zonas protegidas (`dispatch_engine`, `pricing_service.dart`, `finalizePurchase`, `bora_tokens`,
  webhook Stripe, RLS de `orders`/`wallets`/`ledger`, `quote_order_pricing`): há ordem do Danilo
  para os blocos DINHEIRO, mas cada mexida prova-se em rollback, depois com pedido `is_test_order`,
  e vai ao relatório na secção "ISTO MEXE EM PAGAMENTO/DINHEIRO". A Trava do repo
  (`.claude/settings.json`) não se contorna.
- `versionCode`: é do CI.
- Segredos: nunca em ficheiro versionado (o repo é público).

## 4. Autorizações (citar no relatório)
- Danilo, 05/12/2026 10:02 (por voz, à Claude.ai): "Eu autorizo fazer o que mexe com o dinheiro aí."
  "Eu quero que você faça tudo isso que você sugeriu e fazer mais alguma coisa aí para ficar pelo
  menos 90 na nota." "Pode usar skills, as skills de personalidade, skill de design, fazer umas
  coisas mais bonitas, fazer um aplicativo mais personalizado também, um negócio bem bonito. Então
  eu autorizo tudo isso aí."
- Regra dele de 04/12: o que pede para a app vale como aprovado e publicado nas 3.
- O prompt foi escrito pela Claude.ai; a ordem de o executar na nuvem chegou na sessão do Claude Code
  de 05/12 (mensagem que cita o pedido dele das 10:02).

## 5. Decisões já tomadas (valores desta missão)
Regras de dinheiro que NÃO mudam: parceiro 10% visível + 5% no preço + 5% taxa de serviço;
não-parceiro balcão + 15% e taxa 2,50 € até 4 km (+0,50 €/km); estafeta 3,80 € + 0,20 €/km
(+0,80 € + 30% do lucro no não-parceiro); dinheiro até 40 €; tokens ROUND(preço × 3),
1 token = 0,005 €, o cliente usa no máximo metade do valor dos tokens que tem.

Valores novos:
- B15 Garantia de pontualidade: mais de 15 min depois da hora prometida, sem culpa do cliente, não
  agendado: 200 tokens (1 €); máximo 1 por dia por cliente; teto mensal 60 € (configurável).
- B18 Destaque Bora: 5 €/semana na categoria ou na pesquisa; 7 €/semana na página inicial; 7, 14 ou
  30 dias; máximo 3 destaques por categoria; etiqueta "Patrocinado"; paga no acerto semanal (linha
  própria) ou por cartão; o admin aprova; foto real da loja.
- B30 Levantar já: mínimo 10 €, sem taxa, 1 vez por dia; Stripe Connect se houver conta ligada,
  senão fila no admin com prazo de 24 h; tabela `payouts`; o acerto semanal desconta.
- B31 Metas da semana: 15 entregas = 5 €; 30 entregas = mais 7 € (12 € no total); teto de 50 € por
  semana para todos os estafetas juntos (configurável).
- B32 Bora+: 4,99 €/mês ou 49,99 €/ano; entrega grátis (taxa base até 4 km; km a mais pagam-se) em
  pedidos a partir de 15 €; primeiro mês grátis DESLIGADO no arranque; não mexe no ganho do estafeta.
- B33 Lista mais barata: lista dividida por duas lojas = +1,50 € por loja a mais, até 2 km entre lojas.
- B35 Entrega de vizinhos: mesma loja, 10 min seguintes, menos de 400 m pela estrada: os dois pagam
  metade da taxa; o estafeta recebe por cada pedido.
- B36 Moeda da Guarda: ganho ROUND(valor × 3) pago pela loja no acerto; uso até metade do valor dos
  tokens, devolvido à loja no acerto; adesão opcional.
- B14 Cartão-presente: 10, 20, 50 € ou valor livre; validade 24 meses (CONFIRMAR na lei e escrever a
  fonte aqui antes de construir).
- B4: pedir avaliação da loja de apps a quem deu 5 estrelas, no máximo 1 vez a cada 90 dias.
- B1: alerta se a falha do MB Way passar 15% num dia.
- Mudança de valor depois de publicado: no painel admin, nunca no código. Cada funcionalidade nasce
  com interruptor em `platform_settings` e entra em `lib/services/interruptores_app.dart`.

## 6. Decisões desta sessão (05/12/2026, Claude Code na nuvem)
- 05/12: a sessão corre na NUVEM (contentor Linux), porque o Controlo Remoto do PC não ligou às
  10:15. O que só dá no PC (fotos do Continente, emulador, cópia para o Obsidian) fica no e2e_log
  com `estado='precisa-pc'`. Migração ou Edge que o conector recuse: `PROPOSTA_*.sql` +
  `COMO-APLICAR.md` e `estado='precisa-claude-ai'`.
- 05/12: o prompt (§3) cita o reembolso para a carteira como 80% saldo + 20% tokens. O livro
  (`regras-do-danilo` §8 e `erros-aprendidos` 31/10) diz que essa regra ACABOU: a escolha é do
  cliente, Carteira Bora = 100% saldo livre, ou estorno total pelo mesmo meio. Vale o livro (é mais
  recente). Esta missão não mexe em reembolsos; nenhum texto novo cita os 80/20.
- 05/12: ramos por fase `ai/2026-12-05-nota-90-<fase>`, pedido de revisão, CI verde,
  `publicar-pedido.mjs`, depois `relancar_ios.py`. Flutter local = 3.41.2, o mesmo do CI.
- 05/12: ordem de ataque na nuvem: primeiro o que não toca nos ficheiros reservados ao pedido 101.
