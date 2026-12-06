# B22 · Depois da entrega — resumo

Ramo `ai/2026-12-06-nota-90-b22`. ⚠️ Mexe em dinheiro (cupões pagos pela loja): a PROPOSTA
**não foi aplicada** em produção; tudo nasce DESLIGADO.


> **Atualização 06/12/2026 (fase 3, sem DROP).** A PROPOSTA já não troca a restrição
> `ledger_entries_type_check` (pedia um DROP CONSTRAINT, e o Supabase pedia confirmação humana).
> O cupão gasto num pedido entregue fica na tabela NOVA `cupoes_loja_razao` (uma linha por pedido,
> valor negativo, só de acrescentar) e o acerto semanal soma dali. O `ledger_entries` não é tocado.
> Onde este resumo diz "linha `cupao_loja` no razão", leia-se "linha na `cupoes_loja_razao`".
> Políticas e o gatilho nascem dentro de `if not exists`. Ver `../fase3-sem-drop/PARTES.md`.

## O que faz

- **Agradecer ao cliente.** No separador Loja da app do parceiro aparece "Depois da entrega".
  A loja vê os pedidos entregues dos últimos 7 dias (só o primeiro nome do cliente) e carrega em
  "Agradecer": abre a mensagem já escrita ("Obrigado pelo seu pedido, Ana! …"), pode mudar e
  envia. Chega às notificações da app do cliente ("Mensagem de Tasca da Prova"). Uma por pedido,
  até 50 por loja em 24 h, só pedidos entregues.
  Os tetos (50 por dia; 3 cupões ativos) contam-se com uma tranca por loja
  (`pg_advisory_xact_lock`): dois pedidos ao mesmo tempo não passam ambos a contagem.
- **Cupões da loja.** "Criar cupão": valor fixo (até 10 €) ou % (até 30 %), pedido mínimo
  opcional, para quem comprou nos últimos 30/90/365 dias, válido 7/14/30 dias. Mostra antes
  "Vai para N clientes". Cada cliente recebe o seu cupão e um aviso ("2,50 € de desconto em
  pedidos a partir de 10,00 €. Válido até 20/12. Oferta da loja."). A loja nunca vê quem
  recebeu, só quantos, quantos usaram e quanto pagou. Pode desligar um cupão (os por usar deixam
  de valer). Máximo 3 cupões ativos por loja.
- **Quem paga.** O cupão gasto num pedido entregue põe uma linha `cupao_loja` negativa no razão
  (só acrescenta) e o acerto semanal da loja soma-a ao líquido, numa coluna própria
  (`cupoes_loja_total`), ao lado da embalagem e do cartão de fidelidade. Bora e estafeta iguais.
  Pedido cancelado devolve o cupão.
- **Sem IA** neste bloco (a mensagem é escrita pela loja).

## Onde está no painel

Menu do admin → Parceiros → **"Depois da entrega (agradecer e cupons da loja)"**
(`lib/screens/admin/admin_depois_entrega_screen.dart`, id `parceiros_depois_entrega`):
ver todos os cupões de todas as lojas e os agradecimentos de 30 dias, ligar/desligar as duas
funções, ver o estado do desconto no pagamento, configurar os 5 limites, desligar um cupão,
exportar CSV.

## Interruptores (todos nascem false)

- `feature_agradecer_cliente` — app (`InterruptoresApp.agradecerCliente`), painel e PROPOSTA.
- `feature_cupoes_loja` — app (`InterruptoresApp.cupoesLoja`), painel e PROPOSTA.
- `cupoes_loja_desconto_no_pagamento` — só servidor; liga junto com a ligação ao checkout
  (POR-DECIDIR). **Enquanto estiver false, não se cria cupão nenhum** (ver Revisão abaixo).
- Limites: `cupoes_loja_max_valor_cents` (1000), `cupoes_loja_max_pct` (30),
  `cupoes_loja_max_ativos` (3), `agradecer_max_por_dia` (50), `agradecer_prazo_dias` (7).

As duas chaves da app estão em `kInterruptoresApp` e no teste de paridade
`test/adendo4_habituais_avaliacao_funil_mapa_test.dart`.

## PROPOSTA

`supabase/migrations/PROPOSTA_20261206_nota90_b22_depois_da_entrega.sql` — 3 tabelas com RLS
(`parceiro_agradecimentos`, `cupoes_loja`, `cupoes_loja_clientes`), funções `parceiro_*` e
`admin_cupoes_loja_resumo` fechadas a anon, `cupao_loja_usar_no_pedido` /
`cupao_loja_desconto_previsto` só para service_role, gatilho `orders_cupao_loja_razao` (entregue →
linha no razão; cancelado → cupão volta), tipo `cupao_loja` no check do razão, coluna
`partner_weekly_settlements.cupoes_loja_total` e remendo **aditivo** por âncoras ao
`compute_partner_weekly_settlement` (âncoras conferidas na produção a 06/12/2026, md5
`cb2ccd124d2f9c090d017e8cc5ee2d36`). Não toca em `post_order_to_ledger`,
`apply_order_financial_split`, `pricing_service.dart`, `finalizePurchase`, `bora_tokens`, Stripe.
Idempotente.

## Prova

`bash docs/propostas/nota-90-2026-12-05/b22/correr_prova.sh` (Postgres 16 local, base
`00_base_local.sql` lida da produção por SELECT, com a cópia exata do acerto de produção).
`saida_prova.txt`: 13 passos + 5c, **TUDO OK**. O PRONTO (passo 9, em rollback com
`RAISE EXCEPTION 'RESULT …'`): cupão de teste de 2,50 € gasto num pedido de teste de 17,00 €
pelo `cupao_loja_usar_no_pedido`, linha `cupao_loja -2.50` no razão, acerto da loja
`cupoes_loja_total -2.50`, líquido 11,20 − 2,50 = 8,70; depois do rollback nada ficou.
**O que a prova NÃO prova:** o valor cobrado ao cliente. Nenhum `create_order` nem `quote` passa
pelo cupão (essa ligação está no POR-DECIDIR); o "14,50 €" do passo 9 é posto à mão por um
UPDATE (`final_total`, `menu_credit_applied_cents`) a imitar esse desenho, e no RESULT chama-se
`cobrado_posto_a_mao`. Só fica provado quando a ligação ao checkout for aplicada e testada.

Reverter: `reverter_b22.sql` (mexe em dinheiro, não aplicado). Recusa se algum cupão já foi
gasto; desfaz o remendo do acerto pelas mesmas âncoras ao contrário, repõe o check do razão,
tira gatilho, coluna, políticas e funções; as tabelas e os dados ficam. O `correr_prova.sh`
aplica, reverte, confere que o acerto volta ao md5 de produção
(`cb2ccd124d2f9c090d017e8cc5ee2d36`), o check do razão à lista de antes e zero
gatilhos/funções/coluna, e volta a aplicar.

Flutter: `test/nota90_b22_depois_entrega_test.dart` (24 testes: modelo, serviço, ecrã do
parceiro, separador Loja, interruptores, PROPOSTA, painel admin) verde; `test/l10n_*` verdes;
os 63 testes que mencionam os ficheiros mexidos verdes; `flutter analyze` sem avisos novos.
Traduções em `tool/l10n/traducoes/pt-en-53-nota-90-b22.json`.

## Revisão de 06/12/2026 (problema que bloqueava)

- **"Dinheiro prometido sem dono" — REAL, corrigido.** O `parceiro_criar_cupao` só conferia
  `feature_cupoes_loja` e mandava logo a cada cliente "2,50 € de desconto… Oferta da loja",
  embora o checkout não descontasse (`cupoes_loja_desconto_no_pagamento` false, ligação em
  POR-DECIDIR). Bastava o admin ligar `feature_cupoes_loja` no painel para clientes reais
  receberem uma promessa que ninguém cumpria.
  Correção: o `parceiro_criar_cupao` agora também exige `_cupao_loja_pagamento_ligado()`
  (os dois interruptores) e recusa com o motivo `pagamento_desligado` antes de gravar o cupão ou
  avisar alguém. App do parceiro: sem desconto no pagamento o botão "Criar cupão" fica parado e a
  frase diz que os cupões abrem quando o pagamento estiver ligado. Painel: o texto do interruptor
  diz que ele sozinho não basta.
  Prova nova: passo **5c** da `prova_b22.sql` (cupões ligados, pagamento desligado →
  `pagamento_desligado`, zero cupões, zero avisos em `in_app_notifications`); o passo 6 liga o
  pagamento só para provar a criação e desliga-o a seguir. Flutter: teste novo "sem desconto no
  pagamento o 'Criar cupão' fica parado e nada vai à base" e a frase de `pagamento_desligado`.
  Escolhi recusar (e não ligar o checkout na mesma PROPOSTA) porque o checkout é valor cobrado ao
  cliente, ao lado do `finalizePurchase`: fica para o "autorizo" (POR-DECIDIR).

## O que falta

1. **"Autorizo" do Danilo** para aplicar a PROPOSTA (dinheiro).
2. **Ligação ao checkout** (`_create_order_core` e `quote_order_pricing`): desenho exato com
   âncoras conferidas em `POR-DECIDIR.md`. Sem ela não se cria cupão nenhum (`pagamento_desligado`).
3. Linha "Cupões da loja" no cartão do acerto semanal do parceiro e "Os meus cupões" no perfil do
   cliente (ver POR-DECIDIR).
