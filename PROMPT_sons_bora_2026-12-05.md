# Missão sons-bora — o toque e os sons próprios do Bora (05/12/2026)

run_id: `sons-bora-2026-12-05`   fluxo e2e_log: `sons-bora-2026-12-05`   data: 05/12/2026
Porta: Claude Code, Controlo Remoto no PC do Danilo (ambiente "bora-app-cloud · Danilo"), repo `bora-app-cloud`. Trabalha num ramo novo `ai/2026-12-05-sons-bora` a partir de `autonomous-night-2026-04-29` e junta-o a `autonomous-night-2026-04-29` no fim (envio para o servidor: `git push origin autonomous-night-2026-04-29`). Precisa do PC por causa do emulador.
Motor: Fable 5.2. Trabalho de volume sem risco (textos, listas) pode ir pela skill `distribuir-trabalho`; código das apps e do servidor fica contigo. Se o limite acabar a meio, grava `.claude/.ai/inbox/CONTINUAR-sons-bora-2026-12-05.md` com o ponto exato e uma linha no e2e_log com `estado='limite'`; a Claude.ai abre a sessão seguinte.

Antes de planear: invoca o CEO-AI (`.claude/skills/ceo-ai/`), segue `danilo-como-trabalhar`, `protocolo-missao-bora` e `pedido-de-gerente`, lê `CLAUDE.md`, `PADRAO_BORA.md` e `business_rules.md`. Não perguntes nada ao Danilo: decide pela opção mais segura, escreve a decisão no e2e_log e segue. Um passo no e2e_log por bloco (estado + prova).

Atenção a outra missão a correr: `nota-90-2026-12-05` (sessão na nuvem, ramo próprio) mexe em `notification_service.dart` e `push-clientes-alvo` (blocos B11 e B12). Mantém as tuas mudanças pequenas e localizadas, faz rebase antes de juntar, e se houver conflito com o trabalho dela resolve mantendo as duas coisas. Escreve no e2e_log o que mudaste nesses ficheiros para a outra sessão saber.

## Autorizações do Danilo (citar no relatório)
- 05/12/2026 12:13: "Eu quero a 2 para os estafetas e limpeza e coisas. Para parceiro, restaurante, esses lugares, eu quero a 3. E aí faz o resto que você falou que ia fazer, pra gorjeta, pra tudo. Faz tudo aí, completo agora. Eu não vou decidir mais nada."
- 05/12/2026 12:15: "Se tiver que pedir permissão para a Apple, pede e faz tudo que tem que fazer."
- Regra dele de 04/12: o que ele pede para a app vale como aprovado e publicado nas 3 (Play Store, Apple, web), sem voltar a pedir.

## 1. O trabalho inteiro
Hoje todos os avisos da app usam o mesmo `bora_alert.wav` (um bip de 0,45 s a 880 Hz) ou o som do sistema. No fim desta missão cada tipo de aviso tem o seu som próprio do Bora, nas 3 plataformas, e o painel admin deixa ouvir e testar cada um.

Os ficheiros já estão no ramo `autonomous-night-2026-04-29`, pasta `assets/toque/` (commits f44087d sons, 74cee3b scripts, 0bc965c vozes, 05/12 ~12:30), cada som em 3 formatos: `.ogg` (Android), `.caf` (iPhone, IMA4, todos com menos de 30 s, que é o limite da Apple) e `.mp3` (app aberta e web). Não regeres os sons; usa estes. Os scripts que os geram estão em `tools/toque/` (só referência, com README).

| som | o que é | quando toca |
|---|---|---|
| `bora_chamada` (24 s, em ciclo) | "ti-di-BÓ-ra, bó-ra!" com marimba e voz de mulher "Bora!" aos 0, 8 e 16 s | ofertas a ESTAFETAS e PRESTADORES: `new_order_offer`, Favores, `cleaning_offer`, `carwash_offer`, `casa_offer`, ofertas de marcação a prestadores de serviços, `order_preassigned` e `order_reassigned`, `testar-toque` |
| `bora_chamada_parceiro` (24 s, em ciclo) | a mesma melodia, só música (steel drum e marimba), sem voz | PARCEIROS (restaurantes, lojas, farmácias, serviços): pedido novo (`new_order`), reaviso de pedidos por aceitar, lembrete de pedido agendado, reserva nova por aceitar, marcação nova do parceiro de serviços, receita nova na farmácia |
| `bora_cancelado` | três notas a descer, suave | pedido/oferta retirado ou cancelado, para qualquer papel: `order_unassigned`, `appointment_cancelled`, `reservation_cancelled`, `reservation_late_cancel`, cancelamentos de limpeza/lavagem/casa, pedido cancelado (cliente e parceiro) |
| `bora_mensagem` | "plim-plim" curto | mensagens de chat (`chat`/`chat_message`) e mensagens do admin (`admin_message`) |
| `bora_pronto` | "ti-di-BÓ" a subir, vai buscar | ao estafeta: pedido pronto na loja; ao parceiro: estafeta a chegar/chegou |
| `bora_gorjeta` | moedas e acorde alegre | gorjeta recebida (estafeta/prestador), recibo semanal pago (`settlement_receipt`), extrato do parceiro |
| `bora_aviso` | "ti-di" suave | todos os outros avisos: estado do pedido para o cliente, compra finalizada, avaliação baixa, lembretes, restaurante do dia e outras promoções, `driver_offline`, aviso de sem sinal, `settlement_reminder` |
| `bora_ja_esta` | "ti-di" + voz de mulher "Já está!" + acorde final | ao cliente quando o pedido é entregue |

Fica como está: `notify-admin-urgent` (o admin continua com o `bora_alert`) e tudo o que é TVDE (fechado, não se toca).

## 2. Blocos

**B1 Android.** Copia os `.ogg` para `android/app/src/main/res/raw/`. O som de um canal não muda depois de criado, por isso cada som tem um canal NOVO, criado no `MainActivity.kt` e no arranque em `lib/main.dart` (definição única em `incoming_job_alert.dart`, como o v4 hoje): `bora_chamada_v1` e `bora_chamada_parceiro_v1` iguais ao `bora_offers_alarm_v4` (USAGE_ALARM, bypass DND, vibração, ecrã bloqueado público; o ciclo continua a vir do FLAG_INSISTENT e o ecrã inteiro do fullScreenIntent); `bora_cancelado_v1`, `bora_mensagem_v1`, `bora_pronto_v1`, `bora_gorjeta_v1`, `bora_aviso_v1`, `bora_ja_esta_v1` (IMPORTANCE_HIGH, USAGE_NOTIFICATION). O `default_notification_channel_id` do Manifest passa a `bora_aviso_v1` (nenhum aviso desconhecido pode cair no canal das ofertas). Em `notification_service.dart`, `oferta_trabalho_aviso.dart`, `incoming_job_alert.dart`, `washer_store.dart` e onde mais for: cada tipo usa o canal e o `RawResourceAndroidNotificationSound` da tabela; o parceiro usa `bora_chamada_parceiro_v1`, o estafeta/prestador `bora_chamada_v1`. Hoje o chat toca no canal das ofertas (v3) — passa ao `bora_mensagem_v1`. Os canais v3/v4 só se apagam no arranque quando nada os usar.

**B2 iPhone.** Copia os `.caf` para `ios/Runner/` e junta-os ao `project.pbxproj` (Resources), como o `bora_alert.wav`. Nas notificações locais do iPhone (`DarwinNotificationDetails`) e no `aps.sound` de cada Edge Function, o nome do `.caf` da tabela.

**B3 App aberta e web.** Regista `assets/toque/` no `pubspec.yaml`. O `SoundService` toca `bora_chamada.mp3` em ciclo para estafeta/prestador e `bora_chamada_parceiro.mp3` para parceiro; os avisos curtos tocam uma vez o `.mp3` do seu tipo quando a app está aberta. O "desbloqueio" de áudio da web usa o mesmo ficheiro.

**B4 Versões antigas não podem estragar.** Um telemóvel com a app antiga não tem os canais novos: se o servidor mandar `channel_id` novo, o Android cai no canal por omissão antigo (o das ofertas, em ciclo); se mandar `.caf` novo, o iPhone toca o som do sistema. Por isso: coluna nova `app_build int` em `driver_push_tokens`, `client_push_tokens`, `partner_push_tokens` e `provider_push_tokens` (migração só com ADD COLUMN); a app nova grava o seu build ao registar/atualizar o token. As Edge Functions só mandam canais e sons novos a tokens com `app_build >=` o build desta versão (constante única em `_shared/`); os outros recebem exatamente o que recebem hoje.

**B5 Servidor.** Antes de publicar cada Edge Function, compara com a versão no ar (`get_edge_function`) — o repo pode estar atrás. Funções: `notify-driver`, `notify-driver-assigned`, `notify-partner`, `notify-cleaner`, `notify-handyman`, `notify-washer`, `notify-service-provider`, `notify-chat-message`, `notify-admin-message`, `notify-client`, `notify-purchase-finalized`, `notify-partner-low-rating`, `settlement-receipt`, `push-clientes-alvo`, `execute-broadcast`, `testar-toque`. As ofertas continuam data-only no Android (a app monta a chamada). Não mudes o reenvio de 20 em 20 s do iPhone nem quem é chamado (dispatch não se toca).

**B6 Avisos que faltam.** (a) Pedido pronto: quando a loja marca o pedido como pronto, o estafeta atribuído recebe "Pedido pronto na <loja>" com `bora_pronto` (se já existir um aviso destes, só muda o som). (b) Gorjeta: quando a gorjeta é cobrada com sucesso (`charge-tip` e os caminhos que gravam gorjeta), o estafeta/prestador recebe "Recebeste uma gorjeta de X €" com `bora_gorjeta`. (c) Entregue: o aviso de pedido entregue ao cliente usa `bora_ja_esta`. Sem mexer em valores nem em quem recebe a gorjeta.

**B7 Alerta crítico do iPhone (tocar com o botão de silêncio ligado).** A Claude.ai pediu hoje à Apple a licença "Critical Alerts" para a app (bundle `pt.boraapp.bora`). NÃO metas o entitlement no projeto antes de a Apple aprovar: o build falha na assinatura. Deixa tudo pronto atrás de um interruptor `ios_alerta_critico_ativo` (platform_settings, falso): pedido da permissão critical ao utilizador e `aps.sound` = `{ critical: 1, name: 'bora_chamada.caf', volume: 1.0 }` (ou o do parceiro) só nas ofertas e no pedido novo do parceiro. Documenta em `docs/` os 3 passos para ligar quando a Apple aprovar (capacidade no identificador, perfil novo, entitlement + interruptor).

**B8 Painel admin (PT-BR).** Página "Sons do app": a tabela da secção 1 (evento → som), botão ▶ para ouvir cada som no navegador, e "Testar no celular de…" (escolher estafeta, parceiro ou cliente) que chama `testar-toque` com o som escolhido e mostra o resultado (aparelhos, enviados, plataformas). O `testar-toque` passa a aceitar admin + `userId` + `som`. Mostra também o estado do interruptor do alerta crítico.

**B9 Voz com licença comercial.** As vozes de mulher ("Bora!" e "Já está!") foram feitas numa ferramenta de TTS cuja licença comercial não está confirmada. Gera com o Gemini TTS (chave da API do projeto) 3 takes de "Bora!" e 3 de "Já está!": voz feminina, enérgica e a sorrir, sotaque de Portugal, o mais parecida possível com as de `tools/toque/voz/`. WAV 44,1 kHz mono em `tools/toque/voz/gemini/`, envia para o servidor e regista `passo='vozes-gemini'` no e2e_log. A Claude.ai faz a mistura e troca os ficheiros de `assets/toque/` numa entrega seguinte; não esperes por isso para publicar.

## 3. Limites
- Apps em PT-PT, painel admin em PT-BR. Não mexer em preços, comissões, ganhos, dispatch_engine, carteira, tokens, Stripe, nem em RLS de orders/wallets/ledger.
- Caminhos oficiais, nunca UPDATE direto em tabelas de pedidos/dinheiro.
- Outro erro que encontres pelo caminho: regista-o no e2e_log e no relatório final; não o corrijas calado.
- Pagamentos de teste sempre em dinheiro; nunca chamar estafeta real em testes (contas de teste).

## 4. Pronto quando (provas no e2e_log)
1. Android no emulador: `adb shell dumpsys notification` mostra os 8 canais novos com o som certo; `testar-toque` de cada som toca com o ecrã apagado (gravação curta de ecrã/áudio guardada em `provas/sons-bora-2026-12-05/`).
2. iPhone: o build do TestFlight tem os 8 `.caf` no bundle (listar) e cada Edge Function manda o nome certo (log de envio).
3. Web: `https://bora-app-web.pages.dev/assets/assets/toque/bora_chamada.mp3` e os outros 7 respondem 200.
4. `get_edge_function` de cada função alterada mostra os sons novos e o filtro por `app_build`; um token antigo (sem `app_build`) continua a receber o aviso antigo (prova por log).
5. Publicado nas 3: Play Store, Apple (TestFlight e envio para revisão) e web; versionCode subido pelo CI, nunca à mão.
6. Relatório final no e2e_log (`passo='relatorio-final'`) e este prompt guardado no Obsidian (`C:\Users\danil\Desktop\Bora`).

No fim: `git push origin autonomous-night-2026-04-29`.

/ctx doctor
/ctx stats
