# B20 · Por decidir (zona protegida)

> **Antes de ligar `feature_equipa_lojas`** (revisão de 06/12/2026): hoje só a permissão
> **"Mexer no menu"** faz alguma coisa na app. **"Aceitar pedidos"** (que vem ligada por
> defeito no convite, `pode_pedidos default true`) fica só gravada: o funcionário não vê
> pedidos (ponto 1). **"Ver dinheiro"** também não dá nada na app: a função
> `equipa_resumo_dinheiro` existe e está provada, mas nenhum ecrã de `lib/` a chama (ponto 3).
> E um funcionário sem loja própria não chega ao ecrã "Equipa" para aceitar o convite
> (ponto 2). Ligar o interruptor antes de decidir 1 a 3 mostra ao dono duas permissões
> que não fazem nada. Decisão do Danilo: esperar pelos pontos 1 a 3, ou ligar só para
> donos com várias lojas ("trocar de loja") e funcionários de menu. Também é dele se
> "Aceitar pedidos" deve continuar ligada por defeito no convite.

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
de uma loja e membro de outra troca no topo e aceita convites em "Equipa". **O
funcionário típico, sem loja própria, nunca chega a "Convites para ti"**: a linha
"Equipa" e o "trocar de loja" só existem dentro do painel do parceiro, e quem não tem
loja é mandado para o registo. Ou seja, por agora o convite só pode ser aceite por quem
já é dono de outra loja.

## 4. Lojas sem dono gravado

Em produção (SELECT de 06/12/2026) 24 das 36 lojas têm `user_` e `user_id` os dois nulos;
uma delas tem um email ligado a uma conta, e esse dono entra pelo `restaurantByEmail`.
O servidor (`equipa_e_dono`) só olha para `user_`/`user_id`, por isso para essas lojas
ninguém é dono da equipa. A app foi alinhada com isso (o "Convidar" já não aparece a quem
abre uma loja sem dono gravado; antes aparecia e dava erro). Para esse dono poder ter
equipa é preciso gravar `user_id` na loja dele: é um UPDATE em `restaurants` em produção,
fica para o Danilo/orquestrador.

## 3. Ganhos e faturas para quem tem `pode_dinheiro`

O resumo do dinheiro para a equipa existe na base (`equipa_resumo_dinheiro`, só leitura,
recusa sem permissão — provado). Os ecrãs de ganhos atuais (`partner_ganhos_resumo`,
faturas, Stripe Connect) continuam só do dono. Ligar esses ecrãs à permissão mexe em
funções de dinheiro: fica para decisão.
