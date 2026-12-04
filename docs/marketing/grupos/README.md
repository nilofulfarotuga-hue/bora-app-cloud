# Robô dos grupos do Facebook — cópia versionada (04/12/2026)

O que corre de facto vive fora do git: os scripts na VPS (`/opt/data/social/`, `/opt/data/scripts/`) e as ordens
fixas no PC (`C:\BoraLocal\projetosflutter\bora_app\orquestracao\ordens-fixas\`, disparadas pelo Agendador às
09:30, 14:30 e 18:30, hora local). Esta pasta é a cópia, conferida por md5 a 04/12 (missão grupos-e-video-04-12).

- `vps-social/grupos_rotacao.py` — NOVO. Estado medido de cada grupo (vai_direto, precisa_aprovacao,
  pagina_nao_entra, por_medir), próximo grupo a publicar (vai_direto primeiro, salta pendentes nossas até 14 dias,
  nunca o mesmo grupo no mesmo dia, tecto 10 por dia, 20 min), resultado de cada tentativa, aviso do Facebook
  (trava o dia e baixa o tecto para 5), resumo do dia e vídeo dos comerciantes (chave `video_comerciantes_aprovado`).
- `vps-social/grupos_plano.py` — o plano diário (cron 09:10). Rebentava desde 02/12 com `KeyError: 'id'`
  (39 grupos sem id); agora usa `gid()` e o estado medido.
- `vps-social/resumo_do_dia.py` — resumo das 21:30: no ar e pendentes, por nome.
- `vps-social/publicar-video-comerciantes-pagina.sh` — reserva: vídeo na página pela API da Meta (uma vez só).
- `ordens-fixas/` — as ordens que a sessão com o Chrome segue.
- `../videos/Bora-video-comerciantes-v1.mp4` (31 MB) e `-grupos.mp4` (3 MB, para o compositor dos grupos).
  Os vídeos não estão no git (pesados): ficam na VPS em `/opt/data/social/videos/` e no PC.

## Quem publica nos grupos (ordem do Danilo, 04/12/2026 19:09)

A sessão automática do Claude Code com `--chrome` é travada pelo modo automático antes de abrir o Facebook
(27/11, 30/11, 02/12 e duas vezes a 04/12). O caminho que dá sempre certo: **a Claude.ai publica pelo Chrome
pessoal (5b260cdd), dentro da conversa com o Danilo, quando ele pede.** O robô da VPS continua a fazer o plano,
a rotação medida e o resumo das 21:30.

- Publicar como página "Bora App Guarda"; no fim voltar o perfil a "Danilo Silva".
- Peça anexada por upload direto (imagem ou mp4) no compositor do grupo. Partilhar um reel da página cai sempre
  em aprovação de administrador, mesmo nos grupos que vão direto.
- Vídeo da página: o mp4 completo lê-se do `progressive_url` HD da página `facebook.com/watch/?v=<id>`.
- Cada publicação vai ao `e2e_log` (fluxo `redes-grupos-auto` ou `divulgacao-comerciantes`).
