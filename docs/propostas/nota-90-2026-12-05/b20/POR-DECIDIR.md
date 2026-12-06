# B20 · Por decidir (zona protegida)

## 1. "Aceitar pedidos" para o funcionário precisa de mexer na RLS de `orders`

A permissão `pode_pedidos` já fica gravada em `restaurant_members` e aparece no ecrã
"Equipa" e no painel. Mas o funcionário **ainda não vê os pedidos da loja**: quem
decide o que cada pessoa lê e muda em `orders` é a RLS de `orders`, que é zona
protegida (CLAUDE.md §2, AGENTS.md regra 3). Não lhe toquei.

O que falta, para o Danilo autorizar (frase dele com data):

```sql
-- PROPOSTA, NÃO aplicada: o funcionário com pode_pedidos vê e muda o estado dos
-- pedidos da loja onde está ativo. Só acrescenta políticas; não muda as atuais.
create policy orders_equipa_ver on public.orders for select to authenticated
  using (public.equipa_pode(restaurant_id, 'pedidos'));
create policy orders_equipa_estado on public.orders for update to authenticated
  using (public.equipa_pode(restaurant_id, 'pedidos'))
  with check (public.equipa_pode(restaurant_id, 'pedidos'));
```

Cuidado antes de aplicar: o UPDATE deixa mexer em qualquer coluna do pedido (incluindo
valores). O caminho mais seguro é uma RPC `equipa_mudar_estado_pedido(pedido, estado)`
que só muda `status` pelas transições que o painel do parceiro já usa, em vez da
política de UPDATE. Decisão do Danilo.

## 2. Funcionário a entrar pela app do parceiro

O `PartnerEntryScreen` abre a loja de que a pessoa é DONA (`restaurantByOwner`).
Um funcionário que não tem loja própria cai no registo de parceiro. Para ele entrar
direto na loja da equipa, o portão tem de perguntar também `equipa_minhas_lojas()`
quando não acha loja própria. Não o fiz neste bloco porque, sem a política do ponto 1,
o funcionário abriria um painel sem pedidos (pior do que não abrir). Hoje: quem é dono
de uma loja e membro de outra troca no topo; o funcionário sem loja própria aceita o
convite em "Equipa" quando tiver conta de parceiro.

## 3. Ganhos e faturas para quem tem `pode_dinheiro`

O resumo do dinheiro para a equipa existe na base (`equipa_resumo_dinheiro`, só leitura,
recusa sem permissão — provado). Os ecrãs de ganhos atuais (`partner_ganhos_resumo`,
faturas, Stripe Connect) continuam só do dono. Ligar esses ecrãs à permissão mexe em
funções de dinheiro: fica para decisão.
