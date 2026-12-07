# B31 Metas da semana — as contas, uma a uma

ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização do Danilo a 05/12/2026 10:02 ("Eu autorizo fazer o
que mexe com o dinheiro aí"), com os valores do prompt nota-90: 15 entregas = 5 €, 30 entregas =
mais 7 € (12 € no total), teto de 50 € por semana para todos os estafetas juntos. Nada foi aplicado
em produção. Tudo está pronto em PROPOSTA; a prova correu na base local em ROLLBACK.

## A regra, dita em português

1. Semana do acerto: de segunda às 00:00 a domingo às 23:59:59, hora de Lisboa (a mesma função
   `driver_settlement_week_bounds` que o acerto já usa).
2. Conta como entrega: pedido entregue (`status = 'delivered'`) nessa semana, com o estafeta no
   `assigned_driver_id` (o `user_id`), que NÃO é pedido de teste nem estafeta de demonstração.
   São os mesmos pedidos que o acerto já conta em "Entregas".
3. Ao chegar à 15.ª entrega ganha 5 €; à 30.ª ganha mais 7 €.
4. Teto: a soma de todos os bónus da semana não passa de 50 €. Paga-se por ordem de chegada (a hora
   da 15.ª ou da 30.ª entrega). O degrau que passa o teto recebe só o que sobra; os seguintes, 0.
5. O bónus entra no acerto semanal: `net_balance` = o que já era + bónus. Linha nova no recibo
   "Bónus meta". Os ganhos das entregas, o dinheiro em mão, os reembolsos e os tokens ficam iguais.
6. Interruptor `feature_metas_semana` nasce desligado. Desligado e semana sem metas = 0 €.
   Só a semana EM CURSO pode ficar "congelada": quando o admin liga o interruptor no painel, ou
   quando um estafeta abre a barra com o interruptor ligado. Desligar a meio não tira o bónus
   prometido; mudar valores no painel só vale para a semana seguinte.
7. Semana passada (ou futura) sem linha congelada = 0 €, MESMO com o interruptor ligado. A config
   atual só vale para a semana em curso (correção do revisor de 07/12/2026, abaixo).

## Correção de 07/12/2026: bónus retroativo sem dono (achado do revisor)

Antes, com o interruptor ligado, uma semana SEM linha congelada usava a config atual, fosse qual
fosse a semana. O painel recalcula e grava acertos de semanas passadas
(`admin_list_settlements_for_week` e `admin_corrigir_pago_loja` chamam
`compute_driver_settlement(..., true)`), por isso bastava ligar e abrir uma semana antiga.

Conta à mão com dados reais (só SELECT na produção, 07/12/2026): o estafeta 4f61dd31 tem o acerto
da semana 30/11 em `pending`, 19 entregas, líquido 69,97 €. 19 ≥ 15 → 1.º degrau. Com o erro, ligar
e abrir essa semana no painel passava o líquido a 69,97 + 5,00 = **74,97 €**, pagos pela Bora numa
semana que nunca teve metas (e até 50 € em cada semana antiga sem linha). Com a correção: a semana
30/11 já passou e não tem linha → bónus 0 → continua **69,97 €**.

O que mudou (só na PARTE 1; a PARTE 2 ficou igual, mesmo sha256):
- função nova `_metas_semana_semana_em_curso()` = segunda 00:00 (Lisboa) de agora;
- `_metas_semana_config_da_semana`: linha congelada; senão config atual SÓ se a semana for a em
  curso e o interruptor estiver ligado; senão NULL (= 0 €);
- `_metas_semana_congelar`: só grava a semana em curso;
- `admin_metas_semana_configurar(true, ...)`: congela logo a semana em curso, para a semana em que
  se liga não ficar sem bónus por nenhum estafeta ter aberto a barra.

Provado em ROLLBACK (`saida_prova.txt`, secção "revisor"): relógio da prova em 09/12/2026, liga-se
pelo painel (congela só 07/12), corre-se a cópia verbatim da produção de
`admin_list_settlements_for_week('2026-11-30')` (md5 conferido): os 7 estafetas ficam com
`bonus_meta = 0` e líquido igual ao de antes (A continua 88,00 €, não 100,00 €); congelar uma semana
passada ou futura não grava nada; a barra de uma semana passada diz `ligado=false`. A mesma prova
com a PARTE 1 antiga FALHA.

## Correção 2 de 07/12/2026: valores mudados a meio da semana (achados do revisor)

Antes: com o interruptor ligado e a semana em curso ainda NÃO congelada (ligado numa semana anterior
e nenhum estafeta abriu a barra), mudar os valores no painel valia logo para a semana em curso, e
desligar a meio deixava a semana sem bónus (0 € a quem já tinha chegado aos degraus).

Agora `admin_metas_semana_configurar(p_ligado, p_config, p_motivo)`:
- mudar valores (`p_config`) ou desligar (`p_ligado = false`) congela PRIMEIRO a semana em curso com
  a config de ANTES da mudança (só se o interruptor estiver ligado; desligado não grava nada);
- mudar valores pede motivo (mínimo 5 letras; senão `motivo_obrigatorio` e nada muda); o motivo vai
  para `admin_audit_log.details.motivo`. O painel tem o campo "Motivo da mudança".
- PARTE 2: a sobrecarga nova `driver_settlement_parcelas` de 9 argumentos nasce fechada a anon
  (REVOKE só sobre ela; EXECUTE para authenticated e service_role, igual à de 8 em produção).

Conta à mão (semana 30/11, relógio da prova 02/12): ligado, sem linha congelada; muda-se para
"10=3, teto 20" com motivo → a semana 30/11 fica com 15=5, 30=+7, teto 50; o A continua com
5 + 7 = **12,00 €**. Desligar a meio em vez disso → mesma linha congelada, A continua com 12,00 €.
Provado em ROLLBACK (`saida_prova.txt`, secção "meio da semana").

## A semana simulada (30/11 a 06/12/2026), contas feitas à mão

Todos os estafetas ganham 4,00 € por entrega. O estafeta E é de demonstração (40 entregas: não conta
nem gasta teto). O A tem ainda 2 pedidos de teste, 1 entrega da semana anterior e 1 pedido cancelado
que não contam.

Ordem de chegada aos degraus:

| # | Quem | Degrau | Quando | Bónus | Já usado antes | Pago | Usado depois |
|---|------|--------|--------|------:|------:|------:|------:|
| 1 | B | 15 | seg 30/11 20:00 | 5 | 0 | 5 | 5 |
| 2 | A | 15 | ter 01/12 10:00 | 5 | 5 | 5 | 10 |
| 3 | F | 15 | ter 01/12 11:00 | 5 | 10 | 5 | 15 |
| 4 | D | 15 | qua 02/12 09:00 | 5 | 15 | 5 | 20 |
| 5 | A | 30 | qui 03/12 12:00 | 7 | 20 | 7 | 27 |
| 6 | D | 30 | sex 04/12 18:00 | 7 | 27 | 7 | 34 |
| 7 | F | 30 | sáb 05/12 10:00 | 7 | 34 | 7 | 41 |
| 8 | G | 15 | sáb 05/12 12:00 | 5 | 41 | 5 | 46 |
| 9 | G | 30 | dom 06/12 20:00 | 7 | 46 | **4** (cortado) | 50 |
| 10 | H | 15 | dom 06/12 21:00 | 5 | 50 | **0** (cortado) | 50 |

Bónus por estafeta: A 12, B 5, C 0 (14 entregas), D 12, F 12, G 9, H 0, E 0. Total 50,00 € = teto.

Acerto de cada um (ganhos − dinheiro em mão + bónus):

| Estafeta | Entregas | Ganhos | Dinheiro em mão | Antes (sem B31) | Bónus | Líquido |
|---|---:|---:|---:|---:|---:|---:|
| A | 32 | 32 × 4 = 128,00 | 2 × 20 = 40,00 | 88,00 | 12,00 | **100,00** |
| B | 16 | 64,00 | 0 | 64,00 | 5,00 | **69,00** |
| C | 14 | 56,00 | 0 | 56,00 | 0 | **56,00** |
| D | 31 | 124,00 | 0 | 124,00 | 12,00 | **136,00** |
| F | 30 | 120,00 | 0 | 120,00 | 12,00 | **132,00** |
| G | 30 | 120,00 | 0 | 120,00 | 9,00 | **129,00** |
| H | 15 | 60,00 | 0 | 60,00 | 0 | **60,00** |

Recibo do A (parcelas, em cêntimos): Entregas (32) 12 800 · Bónus meta 1 200 · Dinheiro que recebeu
em mão −4 000. Soma 10 000 = líquido 100,00 €.

Todas estas contas foram conferidas uma a uma pela prova (`saida_prova.txt`, 0 falhas), e ainda:
- interruptor desligado: o acerto dos 8 estafetas é IGUAL ao de antes das propostas (JSON inteiro,
  só com a chave nova `bonus_meta = 0`);
- semana congelada e depois desligada: A continua com 12 €; semana seguinte sem metas: 0 €;
- interruptor ligado e semana passada não congelada (recalculada pelo painel): 0 € para todos;
- linha do acerto já paga não é reescrita (regra que já existia);
- extrato da app e comprovativo por email mostram a linha "Bónus meta" de 12,00 €;
- quem não é admin não vê o painel nem muda valores; `anon` e `authenticated` não chamam
  `metas_semana_bonus_estafeta`.

## Custo máximo para a Bora

50 € por semana (o teto), cerca de 217 € por mês no máximo. Muda-se no painel
(Dinheiro e acertos › Mais dinheiro › Metas da semana).

## O que muda e como se reverte (lista fechada)

PARTE 1 (só coisas novas): `platform_settings.feature_metas_semana` (false),
`platform_settings.metas_semana_config`, tabela `metas_semana_semanas` (RLS sem políticas), funções
`_metas_semana_config_valida`, `_metas_semana_semana_em_curso`, `_metas_semana_config_da_semana`, `_metas_semana_congelar`,
`_metas_semana_atribuicao`, `metas_semana_bonus_estafeta`, `metas_semana_meu_progresso`,
`admin_metas_semana_painel`, `admin_metas_semana_configurar`.

PARTE 2 (acerto): coluna `driver_weekly_settlements.bonus_meta` (0 por defeito); sobrecarga NOVA
`driver_settlement_parcelas` de 9 argumentos (as de 7 e 8 ficam iguais); trocas de texto com guarda
em `compute_driver_settlement` (soma `+ v_bonus_meta`), `extrato_prestador` e
`weekly_closeout_compile` (chamam a sobrecarga de 9). Os corpos antigos ficam guardados em
`bkp_b31_funcoes_20261206`.

Reverter: desligar `feature_metas_semana` no painel basta para as semanas novas (bónus 0). Para tirar
o código: reaplicar o corpo guardado em `bkp_b31_funcoes_20261206.definicao` das três funções.

## O que NÃO muda

Preços, `pricing_service.dart`, despacho, `finalizePurchase`, `bora_tokens`, `stripe-webhook`, RLS de
orders/wallets/ledger, `ledger_entries`, `post_order_to_ledger`, `apply_order_financial_split`,
`driver_transactions`, `driver_balances`, o que o cliente paga.
