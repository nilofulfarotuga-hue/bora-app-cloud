# Missão cancelar-escolha-reserva-2026-11-30 — o que aplicar em produção, pela ordem

> Para a Claude.ai aplicar por MCP (projeto `ojykpzwqrtusfeakzrna`). Da sessão da nuvem não se chamou o
> Supabase nem a Stripe: **nada disto está aplicado**. Autorização do Danilo: 30/11/2026 05:09 e "eu autorizo"
> às 05:33. Não muda preços, comissões nem taxas.
>
> Regra de segurança desta lista: **o interruptor `cartao_reserva_ligado` nasce desligado e só se liga no
> passo 9.** Até lá, tudo o que se aplica aqui não muda o comportamento de nenhum pedido de cartão.

## APLICADO a 30/11/2026 (Claude.ai, "eu autorizo os três" do Danilo às 20:26)

- Passo 1: as três migrações aplicadas (versões 20261130202810, 20261130202908, 20261130202921 — os ficheiros
  foram renomeados para estas versões). Mais duas: 20261130202937 fecha as funções novas a anon e
  authenticated (o REVOKE FROM PUBLIC não chegava: os privilégios por defeito davam EXECUTE a authenticated)
  e 20261130202953 deixa `_texto_destino_reembolso` (só texto) a authenticated, porque o gatilho do aviso
  corre na sessão de quem cancela. Provas 1 a 6 conferidas.
- Passo 2: admin-cancel-order, cancel-order-with-choice, execute-cancellation e support-chatbot publicadas
  com o carregador da linha principal; client-cancel-order v35 copiada da proposta para a pasta oficial e
  publicada pelo carregador deste ramo. As versões no ar antes eram iguais ao repo de antes da missão.
- Passos 3 a 9 (B2, reserva no cartão): NÃO aplicados. `cartao_reserva_ligado` continua false.


## Antes de tudo: o repo não é igual ao ar em três funções

As pastas `create-payment-intent/`, `finalize-order-from-intent/` e `client-cancel-order/` estão trancadas neste
repositório. As versões novas estão em `supabase/functions/_propostas/cancelar-escolha-reserva-2026-11-30/`,
feitas por cima da versão mais nova que o repo tem de cada uma (a v30 e a v17 de
`_propostas/stripe-duas-contas/`, e a v34 da pasta oficial). **Antes de publicar cada uma, ler a versão no ar
(`get_edge_function`) e comparar.** Se a do ar tiver alguma coisa que a proposta não tem, não publicar por
cima: levar para a versão do ar só os blocos marcados `v31`, `v18` e `v35`.

O núcleo do webhook (`_shared/stripe_webhook_core.ts`) não foi editado (o classificador recusou). As três
inserções estão em `_propostas/cancelar-escolha-reserva-2026-11-30/stripe_webhook_core.PROPOSTA.md`.
Confirmar também se a função `stripe-webhook` (conta pessoal) no ar já usa esse núcleo partilhado ou ainda é
o ficheiro grande antigo: se for o antigo, só a `stripe-webhook-empresa` fica a conhecer a reserva, e isso
chega enquanto os pedidos de entrega forem para a conta da empresa.

## Passo 1 — as três migrações (todas inofensivas com o interruptor desligado)

Pela ordem do nome:

1. `supabase/migrations/20261130202810_cancelar_destino_do_reembolso.sql`
   Coluna `orders.refund_destino`; o aviso de cancelamento passa a dizer o destino; alerta dos 10 minutos.
2. `supabase/migrations/20261130202908_cartao_reserva_cobrar_depois.sql`
   Settings da reserva (desligada), colunas `orders.reserva_*`, gatilho e ronda de 2 em 2 minutos.
3. `supabase/migrations/20261130202921_cartao_reserva_portoes_aceitam_reservado.sql`
   Dois portões passam a aceitar "reservado". Muda as funções pelo texto que está no ar; se rebentar com
   "linha do pagamento nao encontrada", a função no ar já não é a do repo: ver à mão, não forçar.

Foram provadas num Postgres local (base de brincar), aplicadas duas vezes seguidas:
`bash supabase/tests/cancelar-escolha-reserva-2026-11-30/provar.sh` → 9 provas, "TODAS AS PROVAS PASSARAM".

Conferir depois de aplicar:

```sql
-- 1. o interruptor está desligado e os settings existem
select key, value from platform_settings
 where key like 'cartao_reserva_%' or key = 'suporte_cancelamento_alerta_minutos' order by key;

-- 2. as duas tarefas agendadas existem
select jobname, schedule, active from cron.job
 where jobname in ('suporte-cancelamento-por-aprovar', 'reserva-cartao-varrer');

-- 3. o texto do aviso (o caso da Isabel: cartão, pago, escolheu saldo)
select public._texto_destino_reembolso('card','paid','carteira',0,23.10,0,'admin');
-- esperado: O reembolso fica no teu saldo Bora, já disponível.
select public._texto_destino_reembolso('mbway','paid','meio',0,23.10,0,'admin');
-- esperado: O reembolso volta ao teu MB Way, normalmente na hora.

-- 4. os dois portões aceitam o reservado
select position('authorized' in pg_get_functiondef('public.agendados_nao_parceiros_despachar()'::regprocedure)) > 0 as agendados,
       position('authorized' in pg_get_functiondef('public.fn_orders_encomenda_telefone_porteiro()'::regprocedure)) > 0 as porteiro;

-- 5. as funções novas estão fechadas a anon e authenticated
select p.proname, has_function_privilege('anon', p.oid, 'EXECUTE') as anon,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') as autenticado
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public' and p.proname in ('_texto_destino_reembolso','_cron_alerta_cancelamento_por_aprovar',
       '_reserva_cartao_chamar','_cron_reserva_cartao_varrer');
-- esperado: tudo false

-- 6. o cofre tem os dois segredos que o gatilho usa (já são usados por outras funções)
select name from vault.decrypted_secrets where name in ('project_url','service_role_key');
```

## Passo 2 — funções do bloco B1 (escolha do destino). Podem ir já.

Todas com o mesmo `verify_jwt` que têm hoje. Todas levam os `_shared` do repo (incluindo o novo
`_shared/reserva_cartao.ts`).

| Função | Versão | O que muda |
|---|---|---|
| `admin-cancel-order` | v17 | aceita `refund_destination` (`carteira` ou `meio`); modo `previsao` para o painel; liberta reservas |
| `cancel-order-with-choice` | v21 | guarda a escolha; texto certo num pedido só reservado |
| `execute-cancellation` | v18 | guarda o destino; aprovar com "cartão" num pedido só reservado deixa de dar erro |
| `support-chatbot` | v37 | a ferramenta de cancelar leva o destino; MB Way "na hora"; leva o ficheiro novo `destino_reembolso.ts` |
| `client-cancel-order` | v35 (proposta) | guarda a escolha; liberta a reserva |

Conferir: no painel, abrir "Cancelar pedido" num pedido pago com cartão. Tem de aparecer "Para onde vai o
dinheiro", com as duas opções e a frase da taxa da Stripe. Sem a v17 no ar, o painel mostra "Não foi possível
ler o pagamento" e o cancelamento segue para o cartão, como antes.

O playbook `CANCEL_PRE_PURCHASE` v2 (que já escreve "DINHEIRO PARA: …" no motivo) continua a funcionar. Pode
passar a mandar também o campo `refund_destination`; as duas formas são lidas.

## Passo 3 — funções do bloco B2 (reserva no cartão). Interruptor continua desligado.

Pela ordem. A que cria o pagamento vai no fim, porque é a única que lê o interruptor.

3. `capturar-reserva-pedido` (nova, `verify_jwt = true`; dois ficheiros: `index.ts` e `logica.ts`, mais os
   `_shared`). Com o interruptor desligado não tem trabalho.
4. `finalize-order-from-intent` v18 (proposta).
5. Núcleo do webhook v39 (as três inserções da proposta) e republicar `stripe-webhook-empresa` (e
   `stripe-webhook`, se usar o núcleo).
6. Na Stripe, nos destinos do webhook: acrescentar o evento `payment_intent.amount_capturable_updated`.
7. `create-payment-intent` v31 (proposta).

Conferir depois do passo 7, ainda com o interruptor desligado: fazer um pedido normal de cartão (ou olhar
para o próximo pedido real) e ver que nasceu `paid` como sempre, com `reserva_cents` vazio.

```sql
select id, payment_status, reserva_cents, stripe_charge_cents, created_at
  from orders where payment_method = 'card' order by created_at desc limit 5;
```

## Passo 8 — ensaio com uma conta só

```sql
-- só a conta do Danilo reserva; todos os outros clientes continuam a ser cobrados logo
select public.admin_update_setting('cartao_reserva_piloto', to_jsonb('<id de utilizador do Danilo>'::text));
select public.admin_update_setting('cartao_reserva_ligado', 'true'::jsonb);
```

(Se o `admin_update_setting` exigir sessão de admin, fazer pelo painel: Configurações, grupo "pagamentos".)

Dois pedidos de prova, com a app atualizada, num mercado, pagos com cartão:

- **Prova A, cancelar antes de o estafeta aceitar.** O pedido nasce `authorized`. No rastreio aparece "Valor
  reservado no teu cartão". Cancelar: não há escolha de destino, diz "não pagas nada".
  ```sql
  select id, status, payment_status, reserva_cents, reserva_libertada_em, stripe_charge_cents
    from orders where id = '<pedido>';
  -- esperado: cancelled · cancelled_no_charge · reserva_libertada_em preenchido · stripe_charge_cents 0
  select estado, detalhe from e2e_log where fluxo = 'reserva_cartao' and passo = '<pedido>';
  ```
  Na Stripe: o pagamento aparece "Cancelado", sem reembolso e sem taxa.
- **Prova B, deixar o estafeta aceitar.** Segundos depois de aceitar:
  ```sql
  select status, payment_status, reserva_capturada_em, stripe_charge_cents from orders where id = '<pedido>';
  -- esperado: driverAccepted · paid · reserva_capturada_em preenchido · stripe_charge_cents = reserva_cents
  ```

## Passo 9 — abrir a todos

```sql
select public.admin_update_setting('cartao_reserva_piloto', '""'::jsonb);
```

Recomendado antes: subir `app_min_supported_version_code` (e o do iPhone) para o build publicado por esta
missão. Uma app antiga não rebenta com um pedido reservado, mas lê o estado como "pendente" e não mostra o
aviso da reserva.

## Como desligar

```sql
select public.admin_update_setting('cartao_reserva_ligado', 'false'::jsonb);
```

Os pagamentos novos voltam a ser cobrados logo. As reservas que já existirem continuam a ser cobradas ou
libertadas pela `capturar-reserva-pedido` (ela não lê o interruptor, de propósito).

## Vigiar nos primeiros dias

```sql
-- reservas vivas, e as que estão a falhar
select id, status, payment_status, reserva_cents, reserva_expira_em, reserva_tentativas, reserva_erro
  from orders
 where payment_status = 'authorized'
    or (reserva_cents > 0 and reserva_capturada_em is null and reserva_libertada_em is null)
 order by created_at;

-- o que a função fez (passo = id do pedido; a tabela e2e_log não tem a criação no repo:
-- ordenar pela coluna da data que ela tiver)
select * from e2e_log where fluxo = 'reserva_cartao' limit 50;

-- eventos do webhook da reserva
select event_id, received_at, processed_at, last_error from stripe_webhook_events
 where type = 'payment_intent.amount_capturable_updated' order by received_at desc limit 20;
```
