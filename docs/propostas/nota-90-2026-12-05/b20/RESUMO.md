# B20 · Equipa e várias lojas — resumo

Ramo `ai/2026-12-06-nota-90-b20` (a partir de `autonomous-night-2026-04-29`). Nada aplicado em produção.

## O que faz

- **Equipa da loja.** No separador "Loja" da app do parceiro aparece a linha **Equipa**
  (`lib/screens/partner/equipa/partner_equipa_screen.dart`). O dono convida pelo email da
  conta Bora e escolhe três permissões: **aceitar pedidos**, **mexer no menu**, **ver dinheiro**.
  Pode mudar as permissões (tocar na pessoa) e retirar (ícone). A pessoa convidada vê o
  convite no mesmo ecrã ("Convites para ti") e aceita — **só se já tiver loja própria**
  (quem não tem loja não chega a este ecrã; ver POR-DECIDIR ponto 2). Só quem está gravado
  como dono (`user_id`/`user_`) vê o "Convidar". Um único laranja no ecrã: "Convidar".
  Atenção: hoje só "mexer no menu" tem efeito; "aceitar pedidos" e "ver dinheiro" ficam
  gravadas mas ainda não abrem nada na app (POR-DECIDIR).
- **Várias lojas.** No topo do painel do parceiro aparece o botão **Trocar de loja**
  (`lib/widgets/partner/trocar_loja_topo.dart`) quando a pessoa tem 2 ou mais lojas: as de
  que é dona (lidas pelas **duas** colunas de dono, `restaurants.user_` e `user_id`) e as da
  equipa onde está ativa. Escolher troca a loja aberta (`AuthStore.setPartnerRestaurant`).
- Serviço `lib/services/equipa_service.dart` e modelo `lib/models/equipa_loja.dart`; só chamam
  as funções `equipa_*` (nunca escrevem direto na tabela).
- Textos PT-PT com inglês em `tool/l10n/traducoes/pt-en-53-nota-90-b20.json` (dicionário gerado).

## Onde está no painel admin (PT-BR)

**Parceiros → Equipa e várias lojas** (`lib/screens/admin/admin_equipa_lojas_screen.dart`,
id `parceiros_equipa_lojas` no `admin_menu_registry.dart`): ver todas as equipas (filtro
convidados/ativos/retirados), ligar/desligar, configurar o máximo de pessoas por loja,
retirar alguém e exportar CSV (planilha). O interruptor está também na lista
`kInterruptoresApp` das definições.

## Interruptor

`feature_equipa_lojas` — nasce **desligado** na app (`InterruptoresApp.equipaLojas`, recurso
`false`) e na PROPOSTA. Desligado: a linha "Equipa" e o "Trocar de loja" não aparecem, e na
base a equipa perde o acesso (o dono continua). Configuração: `equipa_max_membros` (10).

## PROPOSTA

`supabase/migrations/PROPOSTA_20261206_nota90_b20_equipa_lojas.sql` (idempotente; como
reverter no cabeçalho):
- tabela `restaurant_members` com RLS (dono vê a equipa da loja, cada pessoa só a sua linha,
  admin tudo; ninguém escreve direto);
- `equipa_e_dono` (lê `user_` **e** `user_id`), `equipa_pode`, `equipa_convidar`,
  `equipa_atualizar`, `equipa_retirar`, `equipa_aceitar`, `equipa_meus_convites`,
  `equipa_minhas_lojas`, `equipa_resumo_dinheiro` (só leitura) — todas fechadas a `anon`;
- políticas **adicionais** em `products` para o membro com `pode_menu` (as do dono ficam iguais).
Não mexe em dinheiro, ledger, tokens, nem na RLS de `orders`.

## Prova

Postgres 16 local, base descartável: `bash docs/propostas/nota-90-2026-12-05/b20/correr_prova.sh`
→ `saida_prova.txt` (14 blocos, **TUDO OK**, PROPOSTA aplicada duas vezes). O ponto pedido —
**RLS com o JWT de um funcionário de teste sem acesso ao dinheiro** (`set local role
authenticated; set local request.jwt.claims = '{"sub": ...}'`) — é o bloco 9: só vê a própria
linha da equipa, `equipa_resumo_dinheiro` devolve `sem_permissao` sem números, lê 0 linhas de
`orders` (com as 3 políticas SELECT de `orders` copiadas de produção; o controlo 9c-dono mostra
que, com as mesmas políticas, o dono lê os 3 pedidos da loja dele, por isso o 0 é real), não muda as próprias permissões, não mexe no menu, não convida, e o INSERT direto é
recusado. O gerente com dinheiro vê 32,50 € de 2 pedidos entregues (bloco 10); o dono vê as
duas lojas pelas duas colunas (blocos 4 e 11).

Flutter: `test/nota90_b20_equipa_lojas_test.dart` (modelo, serviço, ecrã do parceiro, trocar de
loja, separador Loja, interruptor/PROPOSTA, menu admin, ecrã admin) verde; `test/l10n_*` e os
testes que mencionam os ficheiros mexidos verdes (1315 casos); `flutter analyze` sem erros
nem avisos novos; Juiz anti-trapaça limpo.

## O que falta

Ver `POR-DECIDIR.md`: (1) "aceitar pedidos" do funcionário precisa de política/RPC em `orders`
(zona protegida); (2) o portão de entrada do parceiro ainda não leva um funcionário sem loja
própria direto à loja da equipa; (3) ecrãs de ganhos/faturas ligados a `pode_dinheiro`.
Aplicar a PROPOSTA em produção e ligar o interruptor é do orquestrador.
