# Placar: 5 números, semana contra a anterior

Semana = segunda 00:00 a domingo 24:00, hora de Lisboa. Ler da vista (depois de aplicada):

```sql
set statement_timeout = '8s';
select * from public.placar_semanal order by semana desc limit 2;
```

| Número | O que conta | Melhor é |
|---|---|---|
| erros sem ok | linhas do `e2e_log` com estado falhou/erro/bloqueado sem uma linha ok/feito depois no mesmo fluxo e passo | menos |
| despacho falhado | tarefas do `despacho` com estado falhou, por agente (`para`) | menos |
| gasto de IA | soma de `ia_gastos.custo_usd` (USD); ver também o `poupado_usd` do motor automático | menos, sem parar o atendimento |
| reclamações | `livro_reclamacoes_registo` (recebida_em) + `support_tickets` + `support_escalations` criados na semana | menos |
| tempo de entrega | média e mediana de `delivered_at - created_at` em minutos, pedidos entregues sem `is_test_order` e abaixo de 6 h | menos |

Consultas de reserva (se a vista ainda não existir), uma de cada vez e com limite de tempo (nunca `count(*)` sem
filtro de data, regra de 13/12):

```sql
set statement_timeout = '8s';
-- erros sem ok (por semana)
select count(*) from e2e_log e where e.created_at >= :ini and e.created_at < :fim
  and e.estado in ('falhou','erro','bloqueado')
  and not exists (select 1 from e2e_log o where o.fluxo = e.fluxo and o.passo = e.passo
                  and o.created_at > e.created_at and o.estado in ('ok','feito'));
-- despacho falhado por agente
select para, count(*) from despacho where created_at >= :ini and created_at < :fim and estado = 'falhou' group by 1;
-- gasto
select round(sum(custo_usd)::numeric, 2), round(sum(poupado_usd)::numeric, 2) from ia_gastos where quando >= :ini and quando < :fim;
-- tempo de entrega
select count(*), round(avg(extract(epoch from delivered_at - created_at)/60)::numeric, 1)
from orders where delivered_at >= :ini and delivered_at < :fim and not coalesce(is_test_order, false)
  and delivered_at > created_at and delivered_at - created_at < interval '6 hours';
```

Página `placar-semanal`: os 5 números das duas semanas, a diferença em percentagem e uma frase por número
("subiu porque…", só com causa provada; sem causa, "causa por ver").
