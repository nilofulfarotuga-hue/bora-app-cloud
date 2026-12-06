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

## 7. Adendos de 05/12/2026 (valem sobre o prompt onde diferirem)

### Adendo 1 (Claude.ai, 10:25) — nada de "só o Bora tem"
O Bora+ e a entrega de vizinhos (Fase 5) NÃO são exclusivos do Bora: Glovo Prime e Uber One já
existem; a Uber Eats testou partilhar estafeta em 2018 e a Grab tem o Shared Saver. Fazem-se na
mesma. Em textos públicos (app, site, anúncios, lojas de apps) nunca se escreve "só o Bora tem"
nem "nenhuma outra app".

### Adendo 2 (Danilo, 10:21, dinheiro autorizado) — "Indica um amigo e ganha 5 € em tokens"
Entra na Fase 2, a seguir ao B6.
1. Link pessoal curto `boraguarda.com/c/<código>` (o código de `referral_codes` continua a valer).
   Abre a App Store no iPhone, a Play Store no Android e `app.boraguarda.com` no computador. O
   convite fica aplicado sozinho ao criar conta: Play Install Referrer no Android; parâmetro na
   web; no iPhone a página mostra o código grande para copiar e o registo pergunta "Tens um
   convite?" já preenchido a partir da área de transferência, com aviso. Cliques em `link_clicks`.
2. Ecrã Convidar (`referral_screen.dart`): WhatsApp, Facebook, Email, SMS, Copiar link e a
   partilha do telemóvel, com mensagem em PT-PT que leva o link.
3. Entrada visível: faixa na página inicial, Perfil, e depois de um pedido entregue com 5 estrelas.
4. Prémio: 1000 tokens (5 €) para quem convida e 1000 para o amigo quando o amigo recebe o
   1.º pedido. Erro a corrigir: a função do prémio faz cêntimos/5 e, com os 500 cêntimos das
   definições, paga 100 tokens (0,50 €); o certo é tokens = cêntimos × 2 (1 token = 0,005 €).
   O ecrã diz "pedido mínimo €20" e o servidor usa 10 € (`referral_min_first_order_cents=1000`):
   alinhar o texto ao servidor. `referral_invites` está vazia: ninguém recebeu a menos.
5. Antifraude: o mesmo telemóvel, aparelho ou cartão não conta duas vezes; ninguém se convida a
   si próprio; teto de 20 convites pagos por mês por pessoa (configurável).
6. Painel admin, por pessoa: cliques, contas criadas, primeiros pedidos e tokens pagos.
Pronto: link de teste nas 3 plataformas leva ao sítio certo; conta de teste criada pelo link fica
com o convite sem escrever; prova em rollback de 1000 + 1000 tokens no 1.º pedido entregue; funil
no admin.

### Adendo 3 (Danilo, 10:27)
A. **Guarda FC fora da app.** O clube não tem nada a ver com o Bora: não aparece em nenhum ecrã,
   texto ou sugestão. No B10 a página inicial reage só à hora, ao tempo e aos feriados.
B. **Tempos justos antes da garantia (B15).** Robô novo "tempos justos": todas as noites calcula,
   por loja, dia da semana e faixa (manhã, almoço 12–15, tarde, jantar 19–22, noite), a mediana e
   o percentil 80 do tempo de aceitação, de preparação, de espera do estafeta na loja e do pedido
   à porta, com pedidos reais (sem testes). Com poucos pedidos, a referência é o tempo que a
   Glovo e a Uber Eats mostram ao público para a mesma loja na Guarda a essas horas; nas cadeias
   (McDonald's, Burger King, KFC) ao fim de semana ao almoço e ao jantar, nunca menos de 40 a 50
   minutos. A app mostra a promessa como intervalo ("35–45 min · até às 13:10"), igual em todos os
   ecrãs (cartões, loja, checkout, seguimento), somando a carga do momento (pedidos em curso na
   loja e estafetas online) e a estrada. Os botões "+ minutos" do parceiro atualizam a promessa e
   avisam o cliente. A garantia (200 tokens) só paga se o pedido chegar mais de 15 minutos depois
   do FIM do intervalo, nunca em agendados, nem quando o atraso é do cliente (morada errada, não
   atende). Liga-se só depois de o robô correr 7 dias e o painel mostrar pelo menos 85% dos
   pedidos dentro do intervalo. No painel: a tabela por loja, dia e faixa, a % a horas e quanto
   custou a garantia no mês. Pronto: tabela com dados reais, um sábado ao jantar no McDonald's
   com intervalo de pelo menos 40–50 min, e simulação em rollback de um atrasado e de um a horas.

### Adendo 4 (Danilo via Claude.ai, ~11:00) e revisão da Claude.ai (e2e 23256)
Reler com olhos de revisor (achados no e2e_log, `fix(achado-N)`); criar agentes, skills e robôs
é permitido (robôs: Haiku, porteiro `ia_claude_pode`, ração diária, `ia_gastos`, interruptor);
ler as notas `revisao-claude-ai` antes de cada bloco; enviar o ramo a cada bloco fechado. Trava:
migração recusada = `PROPOSTA_*.sql` + `COMO-APLICAR.md` e segue-se; não se reescreve, não se
parte, não se tiram palavras para passar; os ficheiros da trava só o Danilo muda. Apple Pay (B1)
fica com a Claude.ai. O achado-10 é bloco próprio no fim da fase 2, sem mudar preços.

### Decisão do orquestrador (05/12 ~14:50)
O texto que os ajudantes do B10 receberam ainda citava os jogos do Guarda FC (erro meu ao
escrever as instruções; registado como achado-48). Corrige-se na junção do B10: nada de jogos,
clube ou futebol em ecrãs, sementes, testes ou comentários.
