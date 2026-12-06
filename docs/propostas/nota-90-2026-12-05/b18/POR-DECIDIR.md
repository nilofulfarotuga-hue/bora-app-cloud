# B18 Destaque Bora — o que fica para o Danilo decidir

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Está tudo pronto — confirma que eu aplico.

## 1. Aplicar as duas PROPOSTAS (por esta ordem)

1. `supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_bora.sql`
   Tabelas, funções e definições do destaque. **Não cobra nada.** Nasce desligado
   (`feature_destaque_bora = false`). Pode ir sozinha: o parceiro pede, o admin aprova, o cliente vê,
   as métricas contam, e as tranches ficam "a cobrar" à espera do passo 2.
2. `supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql`
   A linha "Destaque Bora" no acerto semanal da loja. **Substitui as duas funções de acerto**
   (`compute_partner_weekly_settlement`, `close_partner_week_settlements`) por cópias fiéis das de
   produção (md5 conferido) + só linhas acrescentadas. Nasce com `destaque_cobrar_no_acerto = false`:
   desligado, o acerto é igual ao de hoje, número a número.
   Desfazer: `docs/propostas/nota-90-2026-12-05/b18/reverter_acerto.sql`.

Depois de aplicadas, ligar por esta ordem: `feature_destaque_bora` (painel → Parceiros → Destaque
Bora) e, só com o teu "autorizo", `destaque_cobrar_no_acerto` (Configurações da plataforma, com motivo).

## 2. Prova da função de acerto substituída (a correr por ti, fora do agente)

A trava `protege-banco.sh` não deixa o agente correr DDL em `compute_*_settlement`, nem numa base
local descartável (registado em `docs/TRANCAS.md`). Não foi contornada. O que ficou provado pelo
agente: cópias de produção com md5 igual, diferença da PROPOSTA só de acrescentos, e a linha nova
(`_destaque_total_semana`) a dar -12,00 no destaque de teste (ver `saida_prova.txt`).

Para fechar a prova com as funções substituídas (base local, tudo em ROLLBACK):

```
service postgresql start
bash docs/propostas/nota-90-2026-12-05/b18/correr_prova_acerto.sh
```

Tem de acabar em `FIM: linha do acerto provada (rollback)`: desligado = igual à produção; ligado =
saldo desce 12,00 exatos e a loja só com destaque fica a dever 5,00.

## 3. Pagamento por cartão (quando a loja não tem acerto)

Pedido original: "ou por cartão se não houver acerto". Não feito: precisa de Stripe (PaymentIntent
à loja, conta da Stripe que está no teu nome — não se mexe). Hoje, uma loja sem pedidos nessa semana
continua a ter acerto, só com a linha do destaque (fica a dever, `partner_pays_bora`), e paga pelo
caminho de sempre (MB WAY / transferência para a Bora). Decidir se basta assim ou se queres cartão.

## 4. Pequenas escolhas feitas (mudam-se no painel ou numa linha)

- O máximo de 3 vale para cada lugar: cada categoria, a página inicial e a pesquisa contam à parte.
- **Valor sem dono (a espec só diz 5 €/semana e 7 €/semana): decide tu.** Ficou assim até dizeres:
  30 dias = 30/7 semanas: 21,43 € na categoria/pesquisa, 30,00 € na página inicial. Cobra-se em
  tranches de 7 dias, cada uma na semana (segunda a domingo) em que começa; a última fecha ao cêntimo.
- **Também decide tu:** suspender um destaque aprovado tira-o do ar logo; a tranche da semana em
  curso fica cobrada inteira (mesmo que saia do ar a meio), as seguintes são anuladas.
- "Pedido vindo do destaque" = o cliente tocou no destaque e pediu nessa loja até 24 h depois
  (`destaque_janela_pedido_horas`); cancelados e recusados não contam.
- O cliente sem sessão (antes do login) não vê destaques: as funções nascem fechadas a `anon`.
  Abrir só com um `GRANT EXECUTE ... TO anon` explícito, se quiseres.

## 5. Erro encontrado pelo caminho (não corrigido, não é deste bloco)

Em produção, `close_partner_week_settlements` e `compute_partner_weekly_settlement` executam-se por
qualquer utilizador com sessão (`authenticated=X`). A `compute_` confere o dono; a `close_` não confere
nada e grava os acertos da semana de todas as lojas a pedido de qualquer conta. Não muda valores (é a
mesma conta do fecho de segunda), mas devia ser só do servidor. Proposta: `revoke execute on function
public.close_partner_week_settlements(timestamptz) from authenticated;` — zona de dinheiro, só com ordem tua.
