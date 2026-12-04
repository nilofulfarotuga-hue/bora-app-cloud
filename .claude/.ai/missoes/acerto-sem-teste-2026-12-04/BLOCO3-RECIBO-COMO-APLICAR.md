# Bloco 3 — recibo verde tocável e lido pelo robô (04/12/2026, pedido do Danilo 19:35)

## O que estava partido

Em "A minha conta" só o botão de cada linha reagia ao toque, e a linha "Recibo verde de novembro" não tinha
botão nenhum (o `switch` das ações não conhecia a chave `recibo`). O robô que devia ler os recibos
(coluna `driver_monthly_invoices.recibo_verificacao`, de 15/11, "escrito pela Edge R1b") nunca foi feito:
a coluna estava vazia em todas as linhas.

## O que mudou

- **App** (`minha_conta_screen.dart`): a linha inteira é tocável quando há algo a fazer; vermelho abre o
  sítio certo; amarelo explica; verde não faz nada (o rodapé diz como mudar). O recibo abre o diálogo que
  já existia (câmara, galeria ou PDF → `recibos-verdes` → `driver_mark_invoice_issued`), espera pelo robô
  (até 60 s) e mostra "Recibo confirmado" ou o que está errado, com "Enviar outro".
- **Semáforo** (`minha_conta.dart` → `estadoDoRecibo`): por passar = vermelho; a ler / dúvida = amarelo;
  recusado = vermelho com o motivo do robô; aprovado = verde. Servidor sem o robô = como antes.
- **Robô** (`_shared/recibo_verde_robo.ts`, dentro do `verificar-documento` v4): emitente = NIF da conta;
  adquirente = o NIF que o servidor dá para o mês (519686233 desde novembro); data não anterior ao mês nem
  futura; mês do serviço, se escrito; valor = total do mês ± 0,05 € (base ou total). Claude privado
  (Haiku, pouco seguro → Sonnet). Grava só "bate/não bate", valor lido e motivo — nunca o NIF lido.
  12 testes Deno verdes (`deno test supabase/functions/_shared/recibo_verde_robo_test.ts`).
- **Servidor** (`supabase/migrations/20261204203000_recibo_verde_robo.sql`): gatilho em
  `driver_monthly_invoices` chama o robô por `_robo_documentos_chamar` quando entra/volta a entrar um
  recibo; `meu_recibo_verde_estado` (app); `admin_recibo_verde_decidir` e `admin_recibo_verde_reverificar`
  (painel, com `admin_audit_log`). Não mexe na trava do recibo nem em acertos.
- **Painel** (`admin_recibos_verdes_section.dart`, Fecho do mês): linha do robô em PT-BR e botões
  Aprovar / Recusar (com motivo que a pessoa lê) / Robô: ler de novo.

## Porque não está no ar

O classificador do modo automático recusou publicar a função ("Production Deploy"). A migração NÃO foi
aplicada de propósito: sem a função nova, o gatilho chamaria o robô antigo, que faria uma verificação
completa dos documentos da pessoa a cada recibo. O push deu 403 (patch no livro).

## Ordem para a Claude.ai

1. Publicar `verificar-documento` deste ramo (verify_jwt = false, como estava; versão no ar = 12).
   Ficheiros: `verificar-documento/index.ts` + `_shared/{chaves,documentos_robo,ia_visao,claude,keys,recibo_verde_robo}.ts`.
   Nota: o `_shared/claude.ts` do repositório é mais novo do que o que está no ar com esta função
   (commits 26d5673b e 291f73d1, pesquisa web); `deno check` passa com os dois.
2. Aplicar `20261204203000_recibo_verde_robo.sql`.
3. Prova com o recibo verdadeiro que já existe (estafeta fdbc749d, novembro, 24,75 €):
   ```sql
   select public._robo_documentos_chamar('{"user_id":"fdbc749d-afa4-4455-bff4-87bd82de8f8b","recibo":{"ano":2026,"mes":11}}');
   -- 20-40 s depois:
   select recibo_verificacao from driver_monthly_invoices
    where user_id='fdbc749d-afa4-4455-bff4-87bd82de8f8b' and ano=2026 and mes=11;
   select * from e2e_log where fluxo='robo-recibo-verde' order by id desc limit 3;
   ```
4. Aplicar o patch, abrir o pedido, CI verde, `publicar-pedido.mjs <n> --esperar-ci`, conferir nas 3.
5. Emulador, conta 4f61dd31: "A minha conta" → tocar em "Recibo verde de novembro" → abre o diálogo →
   anexar imagem → o robô responde e a linha muda de cor.
