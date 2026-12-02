# Missão jyosmi-parceiro-2026-12-02 — relatório (Claude Code no PC, Opus 5.5)

Acessos usados: Supabase ojykpzwqrtusfeakzrna (MCP), Canva da conta do Danilo (conector), contas de teste
demo.cliente@bora.app (cliente) e a sessão de admin do Danilo só dentro de uma transação de teste. Nada foi criado
na conta do dono do Jyosmi. Ramo local: ai/2026-12-02-jyosmi-parceiro (a partir de autonomous-night-2026-04-29).

## Em poucas palavras

Fiz o painel do parceiro em inglês e português, a reserva de mesa grátis com mesas com nome, o robô de WhatsApp do
Jyosmi na base e o material de propaganda no Canva. Não consegui publicar: o envio para o GitHub deste PC dá 403
(a credencial só lê), como a 27/11 e 29/11. O código está pronto e testado no ramo local e o pacote vai no livro
(página patch-jyosmi-parceiro-2026-12-02). Também ficou por fazer, por falta de acesso, instalar o robô novo na VPS
e correr as 6 conversas reais; o script está pronto.

## Bloco 1 — painel do parceiro PT/EN

Fiz isto. Usei o sistema de traduções que a app do cliente já tem (texto em português como chave, `'...'.tr`,
dicionário `lib/l10n/strings_en.dart`). Um script marcou mais de mil textos (990 linhas mudadas) em 41 ficheiros do parceiro (pedidos,
aceitar/recusar, pausa, modo ocupado, produtos, opções, horário, reservas, mesas, extratos e acerto semanal,
dados fiscais, pagamentos Stripe, agendados, conta suspensa, login e aprovação). Juntei 831 frases em inglês ao
dicionário (fonte em `tool/l10n/traducoes/pt-en-47-parceiro-2026-12-02.json`); o teste de cobertura diz 0 frases
sem inglês. Botão PT/EN na barra do painel (`PartnerLanguageToggle`); a escolha grava-se na conta
(`restaurants.partner_lang`, função `partner_set_lang`) e aplica-se ao entrar noutro aparelho (`PartnerLangSync`),
por isso vale em Android, iPhone e web. O cliente e o estafeta continuam em português por defeito. Painel admin:
ficha do parceiro, separador Estado, mostra e muda o idioma de cada parceiro.

Verifiquei: `dart analyze` nos ficheiros mexidos, 0 erros e 0 avisos; testes ligados aos ficheiros mexidos (ver
fim); teste novo `test/golden/painel_parceiro_ingles_test.dart` fotografa peças reais do painel em PT e em EN
(`test/golden/_fotos/painel_parceiro_pt_telemovel.png` e `..._en_...`).

Falta isto. Capturas do painel completo na web e no emulador: o PC tinha entre 0,3 e 1,8 GB livres (outras sessões
abertas) e compilar a web ou ligar o emulador pede 3 a 3,5 GB; e sem envio para o GitHub a web não se publica.
Ficaram sem inglês, de propósito: cabeçalhos dos ficheiros CSV exportados para a contabilidade, os textos do admin
(PT-BR) e os ecrãs de outros tipos de parceiro que o Jyosmi não usa (marcações/barbearias, farmácia e impressões em
parte, registo de parceiro novo). A lista completa do que o script encontrou e do que ficou está no e2e_log.

## Bloco 2 — reserva de mesa grátis com mesas com nome

Fiz isto. Servidor (migrações `20261202125347`, `…125424`, `…125440`, também no repo): coluna
`restaurants.reservation_mode` ('prepaid' para todas as lojas; 'free' só no Jyosmi), `restaurant_tables.capacity_min`,
`reservations.meal/is_group_request/origem`; funções `client_reserva_mesas_livres`, `client_create_free_reservation`,
`client_cancel_free_reservation`, `reserva_mesas_de`; o turno (almoço/jantar) sai do horário da loja (pausa das
15:00 às 19:00); a mesa fica presa enquanto o pedido está pendente; mais de 6 pessoas é pedido de grupo sem mesa
presa (como o site deles); uma loja em modo grátis recusa qualquer reserva com sinal (uma app antiga não cobra os
3 €). Mesas do Jyosmi iguais às do site: A1 a A8 (até 2), B1 a B4 (3 a 4), C1 e C2 (5 a 6). A recusa de uma
reserva grátis já não diz "reembolso em curso". App: ecrã novo `FreeReservationScreen` (dia, almoço/jantar,
pessoas, hora, mesa, nome, telemóvel, notas); o ecrã de reserva abre-o sozinho nas lojas grátis; cartão da reserva
no painel com a mesa, "Grátis", turno e origem; o aviso de reserva nova passa a tocar como um pedido, mesmo com a app
fechada, e abre as reservas (estava em falta, PADRAO_BORA 7.4 ponto 2); cancelar do cliente sem falar em dinheiro;
admin: interruptor "Reserva grátis" por loja e "mínimo de pessoas" nas mesas.

Provei no servidor, no próprio Jyosmi, numa transação em que as reservas da loja se ligaram e desligaram (nenhum
cliente as viu): o cliente de teste pediu a B2 para 4 pessoas, 03/12 às 20:00, 0 €; a B2 saiu da lista de mesas
livres; a loja aceitou pelo caminho da área do parceiro; o cliente recebeu "Reserva confirmada ✅"; saiu o alerta de
reserva nova ao admin (push 2 de 2 e Telegram). A trava não deixa apagar dados em produção, por isso a reserva de
teste ficou cancelada (mesa livre) em vez de apagada.

Falta isto. A reserva feita no emulador e o toque no painel do Jyosmi: sem memória para o emulador e o Jyosmi ainda
não tem conta de parceiro (a loja de demonstração não pode abrir reservas por falta de dados fiscais). As reservas
do Jyosmi ficam DESLIGADAS até a versão nova da app estar nas lojas (liga-se no admin, interruptor "Reservas de mesa").

⚠️ ISTO MEXE EM DINHEIRO. Está tudo pronto — confirma que eu aplico: `partner_mark_arrival` dá 2 € de crédito ao
cliente e regista 2 € a pagar ao parceiro mesmo numa reserva grátis. Proposta em
`.claude/.ai/missoes/jyosmi-parceiro-2026-12-02/PROPOSTA-chegada-reserva-gratis.sql`. Até lá a app esconde o botão
"Marcar chegada" nas reservas grátis (só "Sentar na mesa"). Tem de entrar antes de o Jyosmi ter conta de parceiro.

## Bloco 3 — assistente de WhatsApp do Jyosmi

Fiz isto. Tenant `jyosmi-sushi` em `assistant_tenants`, desligado, lista de teste só 351931992662, sem número do dono
(não fala com o Jyosmi a sério), ligado à loja `jyosmi-sushi-guarda` (menu e preços ao vivo da app), com ficha de
conhecimento do site e das redes: morada, horário, quarta fechado, takeaway, rodízio (16 €/19 €, crianças a metade,
só na sala), mesas e reservas, alergénios. O robô passou a poder responder na língua do cliente por loja
(`ficha.idiomas = ["pt","en"]`, em `ferramentas/assistente-negocio/restaurante.py`); as outras lojas ficam só em
português. Testes do robô: 99 de 99 (2 novos da língua). Script `simular_jyosmi.py` com as 6 conversas pedidas
(horário PT, "Do you have a table for 4 tonight?", rodízio, combinados em inglês, alergia a marisco e um pedido
completo que para no resumo do servidor, sem responder "sim": o Jyosmi ainda é loja por telefone e um pedido real
chamaria estafetas e a loja).

Falta isto. As 6 respostas reais: o robô corre na VPS (`/opt/assistente-negocio`), que daqui não alcanço (a trava
recusa a chave SSH e o agente do despacho não chega ao host). Passos para a Claude.ai abaixo.

## Bloco 4 — propaganda

Fiz isto, no Canva do Danilo, arte de IA (Canva AI; o Gemini por API estava sem quota hoje) com os QR verdadeiros por
cima: cartaz A4 "Peça pela app Bora" PT e EN, cartaz A4 "Peça pelo WhatsApp" PT e EN (só imprimir quando o robô
estiver ligado), publicação Instagram/Facebook "Nova parceria" PT e EN com @stranger_oasis. Os 6 QR leem certo a
700 px e também dentro das pré-visualizações. Pasta `C:\Users\danil\Desktop\Bora\jyosmi-material\` com LEIA-ME
(links de ver e editar, legendas PT/EN para marcar @stranger_oasis e a página JYOSMISUSHI), QR e pré-visualizações.
Nada foi publicado.

Falta isto. Os PDF para a gráfica não ficaram no PC: a trava recusa o link de download do Canva (tem uma chave da
Amazon no endereço). Exporta-se no Canva com um clique quando o Danilo aprovar.

## Bloco 5 — publicar

Não feito: `git push` deu 403 (gh "Token scopes: none"). O commit está no ramo local e o pacote no livro.

## Erros encontrados pelo caminho (não corrigidos)

1. Webhook da Stripe (`_shared/stripe_webhook_core.ts`, ~714-732) lê `reservations.guests`, que não existe (é
   `people`): o aviso ao parceiro das reservas PAGAS provavelmente nunca sai. Zona protegida.
2. `admin_loja_decidir_reserva` confirma ao cliente sem dizer a mesa (a do parceiro já diz).
3. O agente `torre` do despacho respondeu à tarefa 2456 sem correr nenhum comando.
4. O `flutter pub get` mexe sozinho em `analysis_options.yaml` e nos ficheiros gerados de linux/macos/windows (não
   entraram no commit).

## PARA A CLAUDE.AI (por esta ordem)

1. Aplicar o pacote do livro (`patch-jyosmi-parceiro-2026-12-02`) no ramo, abrir o pedido de revisão, CI verde,
   publicar com `node .claude/tools/publicar/publicar-pedido.mjs <n.º>` e conferir as 3 plataformas.
2. VPS: copiar `ferramentas/assistente-negocio/restaurante.py` e `simular_jyosmi.py` para `/opt/assistente-negocio`,
   `systemctl restart assistente-negocio`, correr `python3 simular_jyosmi.py` e guardar as 6 respostas; depois
   `update assistant_tenants set mode='teste' where slug='jyosmi-sushi';` e testar com
   https://wa.me/351937501673?text=Ol%C3%A1%20Jyosmi
3. Com o "autorizo" do Danilo: aplicar a proposta de `partner_mark_arrival` ANTES de criar a conta do Jyosmi.
4. Quando a app nova estiver nas lojas e a conta do Jyosmi existir: ligar "Reservas de mesa" do Jyosmi no admin.

## PARA O DANILO

1. Aprovar os 6 desenhos no Canva (links no LEIA-ME) — sim / não.
2. "Autorizo" para a correção dos 2 € na chegada às reservas grátis — sim / não.
