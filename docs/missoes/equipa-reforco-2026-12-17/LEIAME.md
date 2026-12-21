# Missão equipa-reforco-2026-12-17 — Claude Code no PC (Fable 5.1), 17/12/2026 07:20–09:40 UTC

Prompt: página `prompt-equipa-reforco-2026-12-17` do livro (12 758 caracteres). Ordem dos blocos: 1, 4, 2, 3, 5, 7, 6, 8.
Registo passo a passo: `e2e_log` fluxo `equipa-reforco-2026-12-17`. Travas: `docs/TRANCAS.md` (17/12).
Adendos da Claude.ai: 07:23 (nada ao Hugo agora; ovos no fecho de dezembro) e 08:26 (CHECK sem-acao e REVOKE aplicados;
voz nunca masculina crua; achados Mercadona/TVDE ficam com ela).

## Bloco 1 — Emerson (VPS)
- `ops_cron_erros(jobid, horas)` só leitura, para hermes_leitor pela porta `hermes_porta_sql_ler` (migração 20261217080000; REVOKE
  aplicado pela Claude.ai).
- Porta fechada de serviços: `/etc/sudoers.d/hermes-bora` (lista fechada), sshd `Match User hermes-exec` com ForceCommand
  `/usr/local/bin/bora-servico-porta`, chave do contentor em authorized_keys com `restrict,command=`, ferramenta do agente
  `/opt/data/bin/servico <estado|reiniciar> <porteiro|carteiro|baileys|despachante>`. Ficheiros em `.claude/.ai/missoes/…/vps/`.
  Provas: estado e reinício do porteiro pela porta; `id; cat /etc/shadow` recusado; `sudo -l` só com a lista.
- Almas: regra "português de Portugal sempre" em 32 almas (`almas_portugues_20261217.py`) e em `ferramentas/livro-comum/vps/SOUL-base.md`.
- Estado `sem-acao` no despacho (migração 20261217081000, aplicada pela Claude.ai) e no `emerson.py` (`ferramentas/vps/rotinas/emerson.py`):
  deteção a abrir uma linha, nunca depois de NÃO; prefixo fixo em todos os pedidos (língua + regra SEM-ACAO). Achado: a
  primeira versão levava um BACKSPACE dentro da regex (heredoc do Bash) — ver memória `heredoc-bash-estraga-escapes-17-12`.
- 5 tarefas refeitas (2766-2769, 2772) com prova real; 2772 fechou "sem-acao" às 09:09. Prova das 24 h agendada (18/12 07:49).
- Skills emerson/engenheiro/torre atualizadas (repo `.claude/skills/agentes/` e VPS `/opt/data/skills-agentes/`).

## Bloco 4 — WhatsApp da Bora (PC)
- OUVIR: extensão Vigia v11f (`ferramentas/whatsapp-loja/vigia-whatsapp-bora/`): captura pelos blobs de áudio que a página cria ao
  desenhar a bolha (duração decodificada = duração da bolha), diagnóstico dos ganchos, comando `testar_audio`; servidor
  `/transcrever` local. Prova: as duas notas de 16/12 22:04 captadas e transcritas (Groq) — eram para o Danilo, que as recebeu pelo Telegram.
- FALAR: `vps/falar_wa.py` (Gemini Kore se a Claude.ai puser a chave em /root/falar_wa.env → edge-tts Raquel → Piper tugão no
  registo feminino do atendente); PC `cerebro/voz_wa.py` + `dec.voz` → Edge em modo NOTA_DE_VOZ → item de áudio na fila.
  BLOQUEADO: o WhatsApp Web ignora drop/paste/input.files sintéticos (6 versões provadas); o download da wa-js foi recusado
  pelo classificador. O texto sai como reserva (provado 3×). Caminhos para a Claude.ai: emparelhar Baileys (QR) ou permissão
  debugger na extensão.
- ENVIOS: grupo aberto fecha-se antes de enviar; 1 tentativa para áudio; relato com tipo. Prova das 24 h agendada (18/12 08:13).
- RESPONDE CERTO: revisão das 39 saídas no e2e_log (`b4d-revisao-37-saidas`); mudanças: `_sem_repetir_nao_abre` (3.ª vez passa à
  equipa), 2 lições em `voz_licoes` (canal whatsapp), pausa de 24 h depois de resposta à mão + mensagens do cliente ao Danilo
  pelo Telegram (incidente das 07:56 com o 7757).
- Falta a prova final com um áudio real do 931 992 662 (depende de alguém mandar um áudio).

## Bloco 2 — Financeiro
- Livro: `regras-fiscais-bora` (fontes primárias, md5 5c3e24e1…), `contabilidade-caderno`.
- Skills: `.claude/skills/agentes/financeiro/` (8 ficheiros) → VPS `/opt/data/skills-agentes/financeiro/`; perfil Hermes
  `/opt/data/profiles/financeiro` (SOUL em `vps/financeiro-SOUL.md`); `agentes_estado.financeiro`; pg_cron 201 (19:00) e 202
  (segunda 08:00) → migração 20261217084500. Invocação provada.
- Grupo de WhatsApp do contabilista: NÃO lido (sem Chrome nesta sessão) → precisa-claude-ai.

## Bloco 3 — Apoio ao estafeta
- `ferramentas/whatsapp-loja/cerebro/apoio_estafeta.py` + hook em `agente.py`; skill `responder-whatsapp.md`. 3 provas pelo /prova
  (áudio pedido, texto ganhos, áudio documentos) conferidas por SELECT. Registo em `ajuda_estafeta_conversas`.

## Bloco 5 — Email
- `vps/vigia_email.py` + `vigia-email.timer` (2 min), sem IA. Prova: email de cliente → despacho 2786 em < 1 min; publicidade → lixo.

## Bloco 7 — Painel
- `lib/models/organograma_agentes_model.dart` (financeiro), `lib/screens/admin/admin_contabilidade_screen.dart` (novo),
  `lib/widgets/admin/audio_mensagem_whatsapp.dart` (novo), `admin_whatsapp_screen.dart`, `admin_menu_registry.dart`;
  `cerebro/media_storage.py` (PC → bucket `whatsapp-audios`); migração 20261217092000. Testes `test/equipa_reforco_admin_test.dart` 7/7.

## Bloco 6 — Vídeo das sessões do navegador
- Ver e2e_log (prioridade baixa).

## Bloco 8 — Fecho
- Digest `digest-2026-12-17-equipa-reforco`; push do PC dá 403 → remendo em `patch-equipa-reforco-2026-12-17` (gzip+base64).

## Tarde de 17/12 (ordem do Danilo: "faz tudo o que falta")
- Publicação: sessão na nuvem aplicou o remendo do livro e abriu o pedido 188; o publicar-pedido.mjs publica nas 3.
- Nota de voz (4b), quatro vias da extensão provadas e falhadas: v11g arrasto pelo depurador com a página escondida,
  v11i o mesmo com a página à frente (visibilityState hidden → visible), v11h ficheiro no input de anexo (só existia
  image/*), v11j clique verdadeiro no Anexar (o menu não abriu). Caminho que fica: a Baileys da VPS em modo SO_VOZ
  (`vps/patch_ligar_so_voz.py`, `vps/voz_fila.py`): não lê mensagens, não avisa "emparelhada", só manda PTT verdadeiro
  da fila. O servidor do PC (`pc/patch_voz_pela_vps.py`) tenta a VPS primeiro; não ligada → sai logo o texto (sem
  trazer a janela para a frente). Sessão antiga terminada no telemóvel (401) guardada em auth-terminada-401-20261217.
  Falta o Danilo ligar o aparelho no telemóvel da Bora (código no Telegram ou QR no ecrã do PC); a prova corre sozinha.
- Grupo do contabilista: o WhatsApp pessoal é uma conta Business no perfil d9e862e0 e já está aberto noutro separador;
  ler obrigava a tirar-lhe a sessão ("Usar aqui") e o classificador recusou. Fica para a ronda da Claude.ai.
- Bloco 6: `ferramentas/vps/navegador/` (gravar.mjs, navegar, limpar_videos.sh) + emerson.py v5; prova real despacho 2791.
