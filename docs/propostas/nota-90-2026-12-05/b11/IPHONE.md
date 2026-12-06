# B11 no iPhone — Live Activity / Dynamic Island (NÃO feito; fica reportado)

> nota-90-2026-12-05 · bloco B11 · escrito a 05/12/2026 no contentor da nuvem.
> No Android o pedido no ecrã bloqueado ficou feito só em Dart
> (`lib/services/pedido_ecra_bloqueado.dart`). No iPhone não há forma de o fazer
> só em Dart: precisa de um alvo novo no projeto Xcode, que aqui não se cria nem
> se compila. Este documento diz o que falta, para quem o fizer num Mac.

## Porque não se fez aqui

1. A Live Activity vive numa **Widget Extension** (Swift + SwiftUI + ActivityKit):
   um alvo novo dentro de `ios/Runner.xcodeproj`. O contentor é Linux, sem Xcode:
   não cria o alvo, não compila Swift e não consegue provar nada.
2. O alvo novo é **mais um binário para assinar**. A assinatura do iPhone no CI é
   manual e conhece um só pacote (`.github/workflows/build_ios.yml`: perfil
   "Bora App Store" para `pt.boraapp.bora`, e o `ExportOptions.plist` gerado no
   CI só tem essa linha). Com um alvo novo sem perfil próprio, o `flutter build
   ipa` falha com "No profile matching ... was found" e **a publicação do iPhone
   pára toda**, não só esta função.
3. Editar o `project.pbxproj` à mão, sem Xcode para o abrir, é a maneira mais
   provável de partir o projeto inteiro.

## O que falta fazer (por ordem)

### 1. No portal da Apple (conta da Bora, equipa 6ZS4ZU3L5P)
- Criar o App ID da extensão: `pt.boraapp.bora.PedidoVivo`.
- Criar o perfil de distribuição App Store dessa extensão, com o nome
  `Bora App Store PedidoVivo`.
- App Group `group.pt.boraapp.bora` ligado aos DOIS App IDs (app e extensão).
  Só é obrigatório se se usar o pacote Flutter `live_activities` (ele passa os
  dados pela pasta partilhada). Com ActivityKit direto por um canal nativo não é
  preciso App Group.
- Ligar o App Group ao perfil "Bora App Store" que já existe obriga a **gerar o
  perfil outra vez** (o CI vai buscá-lo à Apple no passo "Instalar o perfil").

### 2. Ficheiros a criar em `ios/`
- `ios/PedidoVivo/PedidoVivoAttributes.swift` — `ActivityAttributes` com o id do
  pedido (fixo) e o `ContentState` (título do estado, hora prevista, passo,
  total de passos). É partilhado pelo alvo Runner e pela extensão.
- `ios/PedidoVivo/PedidoVivoLiveActivity.swift` — o desenho: ecrã bloqueado
  (título, hora, barra) e Dynamic Island (compacta, mínima e expandida). Verde
  `#16A34A`, sem nome da loja (pode ser uma farmácia).
- `ios/PedidoVivo/PedidoVivoBundle.swift` — o `@main WidgetBundle`.
- `ios/PedidoVivo/Info.plist` e `ios/PedidoVivo/PedidoVivo.entitlements`.
- `ios/Runner/PedidoVivoCanal.swift` (ou o pacote `live_activities`) — o canal
  que o Dart chama: começar, atualizar e terminar a atividade.

### 3. Ficheiros a mudar
- `ios/Runner.xcodeproj/project.pbxproj` — o alvo novo (iOS 16.1 no mínimo; a app
  continua em 15.0 com `if #available(iOS 16.1, *)`), a fase "Embed Foundation
  Extensions" e a assinatura manual do alvo (equipa + perfil novo). **Só pelo
  Xcode**, nunca à mão.
- `ios/Runner/Info.plist` — `NSSupportsLiveActivities = YES`.
- `ios/Runner/Runner.entitlements` — o App Group, se for usado.
- `ios/Podfile` — bloco do alvo novo, se o pacote o pedir.
- `.github/workflows/build_ios.yml` — (a) o passo que instala o perfil tem de
  instalar também o da extensão; (b) o `ExportOptions.plist` gerado no CI ganha a
  linha `pt.boraapp.bora.PedidoVivo` → `Bora App Store PedidoVivo`.
- Dart: o `PedidoEcraBloqueadoService` já decide o que mostrar por pedido
  (`avisoDoPedido`). No iPhone basta um segundo "mostrador" que, em vez do aviso
  Android, chame o canal nativo com o mesmo título, hora e passo. A decisão e os
  testes servem para os dois.

### 4. Servidor (sem isto a atividade fica parada com o ecrã bloqueado)
No iPhone a app não corre em segundo plano para atualizar a atividade. Quem a
atualiza é um push próprio (`apns-push-type: liveactivity`):
- guardar o "push token" de cada atividade por pedido (tabela nova com RLS);
- uma Edge Function que, quando o estado do pedido muda, manda a atualização (e o
  fim, na entrega ou no cancelamento) para esse token, pelo FCM HTTP v1 (campo
  `apns.live_activity_token`) ou direto à Apple com a chave `.p8`;
- chamá-la do mesmo gatilho que já avisa o cliente (`trg_push_cliente_fase_pedido`).

## O que muda na assinatura (resumo)
| Hoje | Com a Live Activity |
|---|---|
| 1 pacote assinado (`pt.boraapp.bora`) | 2 pacotes (app + `pt.boraapp.bora.PedidoVivo`) |
| 1 perfil no CI ("Bora App Store") | 2 perfis; o da app regenerado se levar App Group |
| `ExportOptions.plist` com 1 linha | 2 linhas |
| Entitlements: push + time-sensitive | + App Group (se usado) |

## Risco
- **Alto para a publicação do iPhone**: qualquer falha de perfil ou de alvo pára o
  `build_ios.yml` inteiro e nenhuma versão nova chega à App Store até se corrigir.
  Fazer num ramo próprio, com o job de assinatura a verde ANTES de juntar.
- A Apple revê a extensão com a app: a primeira versão com ela pode demorar mais.
- Sem a parte do servidor (ponto 4) a atividade mostra um estado velho no ecrã
  bloqueado, que é pior do que não haver nada.
- iPhones com iOS abaixo de 16.1 não têm Live Activity; Dynamic Island só do
  iPhone 14 Pro para cima.

## O que precisa de PC/Mac
- Um Mac com Xcode 15 ou mais novo para criar o alvo, desenhar e compilar.
- Sessão no portal da Apple (conta da Bora) para o App ID, o App Group e os perfis.
- Um iPhone real com iOS 16.1+ para a captura (o simulador mostra a atividade,
  mas não prova o push de atualização).
