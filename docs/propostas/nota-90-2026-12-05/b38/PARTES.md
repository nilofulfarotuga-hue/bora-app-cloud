# B38 · Pede por telefone e paga um familiar — partes por ordem de aplicação

Quem não tem a app liga para o número da Bora. A atendente de voz (`voz-cerebro`) monta o pedido
em voz, lê o resumo com o total da cotação oficial e só com um "sim" claro fecha. O link de
pagamento vai por mensagem (SMS da Bora pela Zadarma; nunca `whatsapp_saida`) a quem liga ou a
um familiar, e o familiar recebe também o aviso de entrega. Não pesa nada na VPS (tudo em
Supabase: Edge + pg_cron).

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (parte 2). Autorização do Danilo: 05/12/2026 10:02, só para
preparar. **Nada foi aplicado em produção.** Tudo nasce DESLIGADO. Contas em `DINHEIRO.md`.

Sem apagar nada (regra da Claude.ai de 06/12/2026 21:15): nenhum DROP; os únicos REVOKE são de
funções e tabelas NOVAS, criadas nas próprias partes; tabelas e índices com IF NOT EXISTS;
funções com CREATE OR REPLACE e nomes novos; políticas só se não existirem; nenhum gatilho.

## As partes

Impressão digital = `md5sum` do ficheiro (fim de linha LF, como está no repo). Todas em
`supabase/migrations/`. Cada parte é idempotente (pode correr duas vezes).

| Parte | Ficheiro | md5 | O que faz | Rollback |
|-------|----------|-----|-----------|----------|
| B38.1 | `PROPOSTA_20261206_nota90_b38_parte1_tabelas.sql` | `03ef66fad8bc628a8e08615b55bbd9a1` | 9 definições (`feature_pedido_telefone`, `pedido_telefone_criar_conta`, `pedido_telefone_sms_ativo` = false; máximo 80 €, link 120 min, 3 por dia, fator de estrada 1,3, RGPD 30 dias, endereço do link), tabelas `pedidos_telefone` e `pedido_telefone_mensagens` (RLS, só o admin lê). | `REVERTER_b38.sql` |
| B38.2 | `PROPOSTA_20261206_nota90_b38_parte2_funcoes.sql` | `610d52c6901c8bc8d49d0d353554a81d` | DINHEIRO. Funções do servidor (montar, cotar pela cotação oficial, confirmar, reservar/ligar/largar o pagamento, sincronizar, mensagens), a página do link (`pedido_telefone_ver`, anon, só leitura) e o painel (`admin_pedidos_telefone_*`). Nunca escreve em orders, rascunhos, carteiras, ledger ou tokens. | Desligar `feature_pedido_telefone`. Esquema: `REVERTER_b38.sql` (recusa com pedido a meio de pagar) |
| B38.3 | `PROPOSTA_20261206_nota90_b38_parte3_cron.sql` | `4f48f4926c39ee7b76389b4cf0e7f1d4` | Cron `pedido-telefone-sincronizar` de 2 em 2 min (chama a Edge com `{"acao":"sincronizar"}`; com o interruptor desligado não faz nada). | `REVERTER_b38.sql` (tira o cron) |

Ficheiros só para desfazer ou provar (NÃO se aplicam com as partes):

| Ficheiro | md5 | Para quê |
|----------|-----|----------|
| `REVERTER_b38.sql` | `ba8b3a1becbbe7324c8e06a097c72f8f` | Desfaz as 3 partes. Recusa com pedidos a meio de pagar. Nunca toca em orders nem em rascunhos. |
| `PROVA_EM_ROLLBACK_b38.sql` | `c11bb41e0de729eb9963efa200ac9795` | Depois de aplicar: trocar o uuid `00000000-0000-0000-0000-000000000000` por uma conta de teste e correr. Compara com a `quote_order_pricing` real e acaba em exceção com `RESULT TUDO CERTO`, sem deixar nada escrito. |

## Código à volta (repo, por publicar)

- `supabase/functions/pedido-telefone/` (NOVA, `verify_jwt = false`: a ação `pagar` é pública e
  só aceita o código de 64 letras; `montar`, `confirmar` e `sincronizar` só com a chave do
  servidor). Geocodifica a morada e mede a estrada pela chave Google do `server_config`; cria o
  rascunho e o PaymentIntent como a app; envia SMS pela Zadarma.
- `supabase/functions/voz-cerebro/index.ts`: 3 ferramentas novas (`procurar_pratos`,
  `montar_pedido`, `fechar_pedido_e_enviar_link`) e as regras do pedido em voz. Só entram ao
  telefone e com `feature_pedido_telefone` ligado; desligado, nada muda.
- `web/pagar.html`: a página do link (resumo, Payment Element da Stripe, estado).
- Painel: `lib/screens/admin/admin_pedidos_telefone_screen.dart` (Clientes → Pedidos por
  telefone) e `lib/services/pedido_telefone_service.dart`; interruptor em `InterruptoresApp` e
  `kInterruptoresApp`.

## COMO APLICAR (Claude.ai, pelo MCP Supabase)

1. Aplicar B38.1, B38.2, B38.3 por esta ordem (`apply_migration`), conferindo antes o md5 de
   cada ficheiro com esta tabela.
2. `deploy_edge_function` de `pedido-telefone` com `verify_jwt = false`; depois `voz-cerebro`
   (mantém o `verify_jwt` que tem).
3. Correr `PROVA_EM_ROLLBACK_b38.sql` com uma conta de teste: tem de acabar em `RESULT TUDO
   CERTO`.
4. Publicar `web/pagar.html` (vai com a web) e a app (painel).
5. Ligar só quando o Danilo disser: `feature_pedido_telefone = true`. O SMS automático precisa
   dos segredos `ZADARMA_API_KEY` e `ZADARMA_API_SECRET` e de `pedido_telefone_sms_ativo = true`;
   até lá as mensagens aparecem no painel como "Sem SMS: enviar à mão".

## Provas locais (Postgres do contentor, base descartável)

`correr_prova.sh` → `saida_prova.txt`: 104 linhas OK. 0 DROP nas partes; o reverter recusa com
pedido a meio de pagar e deixa o esquema igual ao de antes; aplicar 2 vezes = mesma fotografia;
afirmações com as contas à mão; `PROVA_EM_ROLLBACK_b38.sql` dá `RESULT TUDO CERTO` sem deixar
nada escrito; corridas (12 toques em Pagar → 1 reserva; 12 sincronizações → 1 pago, 2
mensagens); a lógica da Edge em Node (telemóvel, código, assinatura da Zadarma igual à conta
feita à parte em Python).

Teste Dart `test/nota90_b38_pedido_telefone_test.dart`: lê as partes e confere 0 DROP, REVOKE só
em objetos novos, interruptores desligados, zonas protegidas de fora, sem `whatsapp_saida`, os md5
desta tabela, a atendente só com o interruptor, e o painel.
