# B19 · Impressão automática do talão de cozinha — resumo

## O que faz

- **App do parceiro (PT-PT)**, separador **Loja** → cartão **"Talão de cozinha"** → ecrã com:
  - "Imprimir sozinho ao aceitar" (escolha guardada NESTE aparelho, porque a impressora é do aparelho);
  - largura do rolo (58 mm / 80 mm) e cópias (1 a 3);
  - pré-visualização do talão de teste, "Imprimir talão de teste" e "Ficheiro para impressora térmica (ESC/POS)".
- No cartão de cada pedido aceite (em preparação): botão **"Imprimir talão"** para (re)imprimir.
- Ao aceitar um pedido (restaurante, loja que não é de comida ou take-away), com o interruptor ligado
  e "imprimir sozinho" ligado no aparelho, o talão sai logo. Na web o navegador mostra sempre a
  janela de impressão (não deixa imprimir sem a pessoa ver); no Android abre a impressão do sistema.
  Com 2 ou 3 cópias sai tudo numa só janela (uma página por cópia). O talão automático já leva
  "Pronto às" com a hora escolhida ao aceitar.
  **Exceção:** aceitar pelo botão da notificação (`accept_partner_order` → `partner_accept_order`)
  NÃO imprime sozinho (a app pode estar fechada); aí usa-se o botão "Imprimir talão" do cartão.
- O talão de cozinha **não leva preços**: código do pedido, tipo (entrega / take-away / agendado),
  hora (Lisboa), "pronto às", primeiro nome do cliente, pratos com opções, nota do cliente, nº de artigos,
  rodapé configurável.
- Bytes ESC/POS gerados em Dart puro (página PC858 para os acentos portugueses). No PDF (letra
  Courier, só Latin-1) aspas curvas, travessões e reticências passam ao simples e emojis saem "?".
- Só se regista no servidor a impressão que saiu mesmo (janela fechada ou partilha cancelada não conta).

Código: `lib/services/talao_cozinha.dart` (puro), `lib/services/talao_cozinha_service.dart`,
`lib/screens/partner/talao_cozinha_screen.dart`, ligações em `lib/screens/partner_dashboard_screen.dart`.

## Onde está no painel (PT-BR)

**Painel admin → Parceiros → "Talão de cozinha (impressão)"** (`lib/screens/admin/admin_talao_cozinha_screen.dart`,
id `parceiros_talao_cozinha` no `admin_menu_registry.dart`): ligar/desligar, frase do rodapé,
pré-visualização do talão de teste (58/80 mm), impressões por loja nos últimos 30 dias (quantas
sozinhas ao aceitar, quantas de teste) e exportar CSV (planilha, hora de Lisboa).
O interruptor também aparece na lista geral de interruptores (`kInterruptoresApp`).

## Interruptor

`platform_settings.feature_talao_cozinha` — nasce **DESLIGADO** na app (`InterruptoresApp.talaoCozinha`,
valor de recurso `false`) e na PROPOSTA (`false`). Desligado: nada aparece na app do parceiro.
Configuração extra: `talao_cozinha_rodape` (texto).

## PROPOSTA (não aplicada)

`supabase/migrations/PROPOSTA_20261206_nota90_b19_talao_cozinha.sql`: as 2 chaves, a tabela
`talao_cozinha_registo` (RLS ligada: dono lê as da loja dele, admin lê tudo; escrita só pela função;
tira também ao `authenticated` o "tudo" que as permissões por defeito de produção dão a cada tabela nova),
`talao_registar_impressao(...)` (só o dono da loja, por `user_id` OU `user_`; pedido tem de ser da loja) e
`admin_talao_resumo(p_dias)` (só admin). Funções fechadas a anon. Sem a PROPOSTA a app funciona
igual (o registo falha calado e o painel diz que falta aplicar).

## Prova

- SQL local (Postgres 16): `bash docs/propostas/nota-90-2026-12-05/b19/correr_prova.sh` →
  `saida_prova.txt`: 10 OK (interruptor false, RLS e anon fechados, authenticated sem escrita direta,
  dono A só na loja dele, pedido alheio recusado, RLS do dono B, dono só pela coluna `user_`, sem
  sessão recusado, resumo do admin com as contas certas, reverter apaga tudo, reaplicar funciona).
  Base: `00_base_local.sql` (tipos lidos em produção; reproduz as permissões por defeito de produção).
- Talão de teste em ficheiro: `talao_teste_58mm.txt`, `talao_teste_80mm.txt`, `talao_teste_58mm.bin`
  (bytes ESC/POS) e `talao_teste_58mm.hex` nesta pasta, gerados com
  `dart run tool/talao/gerar_talao_teste.dart docs/propostas/nota-90-2026-12-05/b19`.
- `test/nota90_b19_talao_cozinha_test.dart` (22 testes): texto e bytes iguais aos ficheiros de
  pré-visualização (`test/fixtures/nota90_b19/`), acentos PC858, cópias/corte, pedido → talão sem
  preços, hora de Lisboa, interruptor esconde tudo, ecrã guarda as escolhas, `aoAceitar` não imprime
  desligado, entrada no painel e CSV.
- Testes que mencionam os ficheiros mexidos + `l10n_*`: verdes. `flutter analyze`: nada novo nos ficheiros mexidos.

## O que falta

- Aplicar a PROPOSTA em produção (precisa de quem aplica migrações) e ligar o interruptor no painel.
- **Bluetooth direto**: ficou em `POR-DECIDIR.md` (pacote com risco para o build e para a Play
  Store). Hoje a térmica Bluetooth no Android imprime pela impressão do sistema ou pela app RawBT
  (partilha do ficheiro ESC/POS).
- Impressão física num rolo real não foi feita (não há impressora neste contentor).
