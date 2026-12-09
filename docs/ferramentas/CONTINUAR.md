# CONTINUAR — missão ferramentas-bora-2026-12-08 (ponto exato, 08/12 ~23:10)

Ramo local: ai/2026-12-08-ferramentas-bora (worktree bridge-cse_01HPEpV8YVPpRm1xHCqEaVwQ), base origin/ai/2026-12-08-professora-bora.

FEITO (com prova): fase 0; fase 1 (livro, md5 igual); servidor (tabelas + 27 funções, Edge ferramentas e
ferramentas-pacote; teste_servidor.mjs 14/14); Professora v2 e Tradutor v2 em web_*/site (testes com servidor
imitado: 32/32 e 50/50); Flutter: ecrã Ferramentas + cartão na página inicial + painel "Ferramentas" (6/6 testes,
dart analyze limpo); docs/DECISOES.md; TRANCAS.

EM CURSO (ajudantes): prova das duas apps contra o servidor verdadeiro com Gemini; ilustrações no Gemini (perfil Bora)
para assets/ferramentas/ e web_*/site/img/.

FALTA:
1. Quando houver imagens: pubspec `- assets/ferramentas/` e conferir o ecrã Ferramentas.
2. Publicar web_professora/site e web_tradutor/site no Cloudflare (painel, perfil Bora, zip) e conferir
   `node docs/ferramentas/testes/conferir_no_ar.mjs <pasta> <url>`.
3. Commit por caminho (sem PNG de provas), patch no livro com md5 (push dá 403), Telegram.
4. e2e_log fases 2, 3, 5, 6; digest-2026-12-08-ferramentas-bora no livro.
5. Para a Claude.ai: aplicar .claude/.ai/missoes/ferramentas-bora-2026-12-08/PROPOSTA-pagamentos.sql; pôr a chave de
   TESTE da Stripe no servidor para provar o pacote; depois ligar pagar_tokens_on / pacote_on (autorizo 08/12 22:23).
