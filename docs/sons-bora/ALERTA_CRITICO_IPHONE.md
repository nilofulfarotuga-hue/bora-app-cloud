# Alerta crítico do iPhone — como ligar

> Missão `sons-bora-2026-12-05`, bloco B7. Ordem do Danilo (05/12/2026 12:15):
> "Se tiver que pedir permissão para a Apple, pede e faz tudo que tem que fazer."

## O que é

Hoje, no iPhone, o pedido novo toca como um aviso urgente (`time-sensitive`): passa o
modo Foco, mas **não toca com o botão de silêncio ligado**. O alerta crítico é a licença
da Apple que deixa o som tocar mesmo em silêncio e em "Não incomodar".

Só serve a quem é chamado para trabalhar: ofertas a estafetas e prestadores
(`bora_chamada.caf`) e pedido novo na loja (`bora_chamada_parceiro.caf`). O cliente nunca
recebe alerta crítico.

## O que já está pronto (e desligado)

- **Interruptor** `ios_alerta_critico_ativo` em `platform_settings` (categoria `operacao`),
  a `false`. Vê-se e muda-se no painel admin: Sistema e Configurações → Sons do app.
- **Servidor**: `supabase/functions/_shared/sons.ts` (`alertaCriticoAtivo` + `somAps`).
  Com o interruptor ligado, as funções que chamam para trabalhar mandam
  `aps.sound = { critical: 1, name: 'bora_chamada.caf', volume: 1.0 }` (ou
  `bora_chamada_parceiro.caf` na loja) aos iPhones com a app nova. Com ele desligado
  mandam o nome do ficheiro, como um som normal.
- **App**: `PushTokenService._pedirAlertaCriticoSeLigado` — no iPhone, com o interruptor
  ligado, pede a permissão de alertas críticos a estafetas, prestadores e parceiros.
- **O que falta de propósito**: a licença (entitlement)
  `com.apple.developer.usernotifications.critical-alerts` **não** está em
  `ios/Runner/Runner.entitlements`. Pô-la antes de a Apple aprovar faz a assinatura do
  build falhar (o perfil não a tem) e o iPhone deixa de sair.

## Os 3 passos para ligar, depois de a Apple aprovar

1. **Ligar a capacidade no identificador.** Em developer.apple.com → Certificates,
   Identifiers & Profiles → Identifiers → `pt.boraapp.bora` → marcar **Critical Alerts**
   (só aparece depois de a Apple aprovar o pedido feito em
   developer.apple.com/contact/request/notifications-critical-alerts-entitlement/).
2. **Perfil novo.** Gerar de novo o perfil de distribuição da App Store de
   `pt.boraapp.bora` (o perfil antigo não traz a licença) e trocar o segredo do perfil que
   o `build_ios.yml` usa. Skill `apple-conta-e-loja`.
3. **Licença no binário + interruptor.** Acrescentar a `ios/Runner/Runner.entitlements`:

   ```xml
   <key>com.apple.developer.usernotifications.critical-alerts</key>
   <true/>
   ```

   Publicar (o iPhone sai pelo `build_ios.yml`). Quando essa versão estiver na App Store,
   ligar o interruptor no painel (Sons do app → Alerta crítico do iPhone). A partir daí a
   app pede a permissão e o servidor manda o som crítico.

## Como desligar

Desligar o interruptor no painel. O servidor volta a mandar o som normal em menos de um
minuto (a leitura fica 60 s em memória) e a app deixa de pedir a permissão.

## Como provar

Painel → Sons do app → "Testar no celular de…" → escolher um estafeta com iPhone → som
"Chamada de trabalho". Com o iPhone em silêncio, tem de tocar. Nos registos da função
`testar-toque` a linha mostra `som=bora_chamada`.
