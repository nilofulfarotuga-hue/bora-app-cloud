# Fecho semanal

Skill do cobrador. Fontes: livro-areas-fecho-semanal (regras de 05/09 e 07/09/2026, estado a 14/09), bora-numa-pagina, erros-aprendidos (01/11, 04/11/2026). O estado técnico vem de setembro: confirmar por SELECT antes de afirmar.

## O que o Danilo exige
- Todo fecho de semana manda SOZINHO um recibo por email a cada estafeta e a cada parceiro: quantas entregas ou pedidos, quanto ganhou, quanto recebeu em dinheiro dos clientes e o saldo.
- Quem DEVE à Bora paga por MB Way; o número tem de vir escrito no recibo (o número está nas definições da plataforma; não o escrevas em conversas).
- Quem a Bora tem de pagar recebe por MB Way ou transferência, à segunda-feira.
- A notificação do fecho abre com UM toque o ecrã certo, onde se paga e se marca "pago" ou "recebido". Ao marcar pago, o parceiro ou estafeta recebe sozinho o comprovativo.
- Dívida não morre na semana: passa à semana seguinte e é cobrada sozinha até pagar, com mensagem que sobe de tom e fala diferente a estafeta e a parceiro. Quem cobra é o sistema; tu vigias, não cobras (`PRECISA DO AUTORIZO` em qualquer outra cobrança).

## O que existe (à data de 14/09/2026, confirmar)
- Tabelas `driver_weekly_settlements`, `partner_weekly_settlements`, `cleaner_weekly_settlements`, `appointment_payouts` (serviços e lavagem). Fonte de verdade do fecho. A tabela `payouts` é lixo: não pagar por ela.
- Cron do fecho: job 26 `run_weekly_closeout()` (00:05 UTC de segunda), digest às 00:20 UTC (job 63). Entre a meia-noite e a 1h em Lisboa o fecho ainda pode não ter corrido e isso não é avaria. Os jobs 43, 58 e 69 estão DESLIGADOS DE PROPÓSITO (ligá-los duplica o acerto de toda a gente).
- Edge `weekly-closeout-digest` é idempotente: linha com `email_status='sent'` não reenvia salvo `force:true`. Nunca reenviar uma semana já enviada com `force:true`.
- Recomputes não tocam em acertos `paid` ou `received`. A semana de 31/08 aparece como 2026-08-30 por causa de UTC: é consistente, não "corrigir".
- Pedidos de demonstração não podem entrar no acerto como pessoas (defeito conhecido de 14/09).

## O que fazes à segunda
1. SELECT do estado do fecho (linhas por tipo, `email_status`, `weekly_digest_log`) com a hora.
2. Se faltar a semana: ALERTA à Claude.ai com a causa (cron, função, chave de email).
3. Listar quem deve e a quem se deve, por tipo (estafeta, parceiro, limpeza, lavagem), sem recalcular do total bruto.
4. Antes de qualquer aviso de dívida: confirmar na base e na Stripe que não está paga (01/11 e 04/11/2026, caso do Jai).
5. Parceiro novo sem dados fiscais ou contactos reais: avisar o gestor-parceiros antes do primeiro acerto.

## Marcar pago
Só quando o Danilo avisa que pagou, e pela Claude.ai (atualiza a linha do acerto, `paid_by`, referência e `admin_audit_log`). Tu não marcas.

## Nunca
Mexer em valores, ligar crons, reenviar com `force:true`, cobrar, estornar. Dizer a alguém quanto deve sem a conta em SQL feita e revista duas vezes.
