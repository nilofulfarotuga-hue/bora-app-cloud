# B18 · Destaque Bora — anúncios dos parceiros (DINHEIRO)

Ramo `ai/2026-12-06-nota-90-b18` · 06/12/2026 · nada aplicado em produção.


> **Atualização 06/12/2026 (fase 3, sem DROP).** O acerto já não traz a cópia inteira do
> `compute_partner_weekly_settlement`: é um remendo por âncoras (só acrescenta), que convive com o
> remendo do B22 (cupões da loja). Antes, aplicar o B18 depois do B22 apagava a linha dos cupões do
> acerto. O `reverter_acerto.sql` desfaz só o remendo do B18. Prova dos dois juntos:
> `../fase3-sem-drop/correr_prova_b22_b18_juntos.sh`.

## O que faz

- **Parceiro (app, PT-PT):** separador "Loja" → cartão "Destaque Bora" (só aparece com o interruptor
  ligado) → escolhe onde (topo da categoria Restaurantes/Supermercados/Farmácia/Lojas, faixa da
  página inicial, topo da pesquisa), quanto tempo (7, 14 ou 30 dias), a data de início, a foto (só as
  fotos reais que a loja já tem) e uma frase curta opcional. Vê o total ("Total: 10,00 € · pago no
  acerto semanal") e pede. Em baixo, os destaques dele com estado, valor, **vistas, cliques e pedidos
  vindos do destaque**; cancela os que ainda esperam aprovação. No acerto semanal aparece a linha
  "Destaque Bora: X € (descontado)" (quando a parte do acerto estiver aplicada e ligada).
- **Cliente:** faixa de lojas patrocinadas, cada cartão com a etiqueta **"Patrocinado"** e a foto real
  da loja, no topo de Restaurantes / Supermercados / Farmácia / Lojas, na página inicial (logo a
  seguir às faixas) e no topo dos resultados da pesquisa. Toque abre a loja. Conta uma vista e um
  clique por cliente, por destaque, por dia. Sem laranja novo.
- **Servidor:** preço fixado quando o parceiro pede (5 €/semana categoria e pesquisa, 7 €/semana
  página inicial, mudáveis no painel), no máximo 3 ao mesmo tempo em cada lugar (verificado no
  pedido e na aprovação, com trinco), foto conferida contra as fotos da loja (no pedido e na
  aprovação), aprovação do admin cria as tranches semanais a cobrar.
- **Acerto (DINHEIRO, PROPOSTA à parte):** linha própria `destaque_bora_total` no acerto semanal da
  loja, só acrescentada às funções de produção; loja sem pedidos mas com destaque também ganha acerto.

## Onde está no painel

Painel admin → **Parceiros → "Destaque Bora (anúncios)"** (`parceiros_destaque_bora`,
`lib/screens/admin/admin_destaque_bora_screen.dart`): ver por estado (aguardando, aprovados,
suspensos, recusados, todos) com foto, valor, o que falta cobrar e métricas; **aprovar / recusar /
suspender** (com motivo, fica no histórico do painel); **ligar/desligar**; **mudar preços e máximo**
(com motivo); **exportar CSV** (planilha). A cobrança no acerto aparece só como estado (liga-se em
Configurações da plataforma, com motivo — é dinheiro). O interruptor também está na lista de
Configurações da plataforma (`kInterruptoresApp`).

## Interruptores (todos nascem DESLIGADOS)

- `feature_destaque_bora` — app (`InterruptoresApp.destaqueBora`, recurso `false`) e servidor.
- `destaque_cobrar_no_acerto` — só servidor, DINHEIRO (na lista de chaves de dinheiro do painel).
- Definições: `destaque_preco_semana_categoria` (5), `destaque_preco_semana_pesquisa` (5),
  `destaque_preco_semana_inicio` (7), `destaque_max_por_lugar` (3), `destaque_janela_pedido_horas` (24).

## PROPOSTAS (não aplicadas)

1. `supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_bora.sql` — 3 tabelas novas com RLS
   (`destaques_bora`, `destaque_cobrancas`, `destaque_eventos`), 9 funções públicas fechadas a `anon`
   (só `authenticated`, cada uma confere quem é) e 8 ajudantes internos fechados a todos. Não escreve
   em orders, ledger, carteiras nem tokens (só LÊ orders para contar pedidos vindos do destaque).
2. `supabase/migrations/PROPOSTA_20261206_nota90_b18_destaque_acerto.sql` — a linha no acerto
   (precisa do "autorizo"). Desfazer: `reverter_acerto.sql`.

Ver `POR-DECIDIR.md` (ordem de aplicação, pagamento por cartão, escolhas feitas, erro encontrado).

## Prova

`bash docs/propostas/nota-90-2026-12-05/b18/correr_prova.sh` (Postgres 16 local) → `saida_prova.txt`:
**71 verificações OK, rollback limpo.** O destaque de teste do princípio ao fim: desligado nada
acontece → ligado, o parceiro pede (recusas: foto que não é da loja, outro dono, dias errados,
categoria inexistente, data passada, repetido) → admin aprova (tranches 2 × 5,00 e 4 × 7,00 + 2,00)
→ 4.ª loja na mesma categoria recusada (máximo 3) → cliente vê com a foto real → 2 vistas, 1 clique,
1 pedido vindo do destaque (cancelado, sem clique, outra loja e fora das 24 h não contam) → **linha
no acerto desta semana = -12,00 €** (0 com a cobrança desligada; soma de todas as semanas 40,00) →
suspender tira do ar e anula as semanas futuras → preço novo só para pedidos novos → ROLLBACK sem
deixar nada. Também conferido: as cópias das funções de acerto têm o md5 de produção e a PROPOSTA só
lhes acrescenta linhas.

Notas do revisor corrigidas (2.ª volta, 06/12/2026), com prova na secção 12 de `prova_b18.sql`:
- Cobrança em dobro: `destaque_pedir` tem trinco por loja (dois pedidos ao mesmo tempo ficam em fila e
  o 2.º recusa); a aprovação volta sempre a recusar um repetido aprovado da mesma loja, lugar e datas.
- Preço que o parceiro não viu: a app manda o total que mostrou (`p_valor_esperado`); se o preço mudou
  entretanto o servidor recusa `preco_mudou`, a app avisa e recarrega o preço novo.
- Rasto da cobrança: `destaque_cobrancas.settlement_id` guarda o acerto em que a tranche entrou
  (escrito pela PROPOSTA do acerto); com o acerto pago/recebido o painel mostra "Já cobrado" e o
  "Falta cobrar" desce.
- Semanas fechadas: a PROPOSTA do acerto acrescenta `destaque_bora_total` ao histórico do parceiro
  (`partner_my_weekly_closeout`) e aos "Acertos da semana" do admin; as duas telas mostram a linha.
  O relatório semanal (PROPOSTA de 05/12, ainda não aplicada) não foi mexido.

Flutter: `test/nota90_b18_destaque_bora_test.dart` (16 testes: modelo, interruptor e paridade, faixa
com "Patrocinado", ecrã do parceiro, painel admin, CSV) verde; `flutter analyze` sem avisos novos nos
ficheiros mexidos; testes `l10n_*` e os que mencionam os ficheiros mexidos verdes. Inglês em
`tool/l10n/traducoes/pt-en-53-nota-90-b18.json`.

## Correção depois da revisão (06/12/2026): datas na aprovação

O revisor tinha razão (achado real): `admin_destaque_decidir('aprovar')` não conferia as datas. Um
pedido que ficou pendente depois do início (ou até depois do fim) era aprovado e gerava tranches
desde `d.inicio`: a loja pagava semanas em que o anúncio nunca esteve no ar e, se a semana já tinha
sido fechada pelo acerto de segunda (`run_weekly_closeout` → `close_partner_week_settlements`, só a
semana anterior), a tranche ficava fora de qualquer acerto e a Bora perdia o valor.

Agora, na PROPOSTA:
- **fim < hoje** → recusa `pedido_expirado` (nada aprovado, nenhuma tranche). O painel explica em
  PT-BR e o admin recusa com motivo.
- **início < hoje ≤ fim** → o destaque passa a começar **hoje**, com os mesmos dias e o mesmo valor
  (a loja recebe o tempo inteiro que pagou; o valor não muda, por isso não se mexe em preço). As
  tranches começam na data da aprovação, por isso a 1.ª cai sempre na semana ainda por fechar. Se o
  novo período pisar outro pedido da mesma loja no mesmo lugar → `ja_tem_destaque_nestas_datas`; o
  máximo de 3 por lugar é conferido nas datas novas. As datas novas ficam no histórico do painel.

Prova nova (secção 9b de `prova_b18.sql`, em `saida_prova.txt`): pedido de 14 dias que começou há 20
dias → recusado `pedido_expirado`, fica pendente com 0 tranches; pedido de 14 dias que começou há 3
dias → aprovado, passa a hoje..hoje+13, tranches `0:5.00,7:5.00` (dias desde hoje), linha desta
semana = -5,00 e semana passada (fechada) = 0, e está no ar; pedido que, mudado para hoje, pisaria
outro da mesma loja → recusado e fica com as datas originais. Teste Flutter novo: mensagens do painel
para `pedido_expirado` e `ja_tem_destaque_nestas_datas`.

## O que falta

- **Aplicar** as duas PROPOSTAS (dinheiro: só com "autorizo") e ligar os interruptores.
- **Correr `correr_prova_acerto.sh`** (a trava do agente não deixa DDL nas funções de acerto, nem local;
  ver `docs/TRANCAS.md`).
- **Pagamento por cartão** quando não há acerto: precisa de Stripe (POR-DECIDIR).
- Cliente sem sessão não vê destaques (funções fechadas a `anon`).
- Não há IA neste bloco (não fala com pessoas).
