# Tradutor Bora v2 (missão ferramentas-bora-2026-12-08)

App web (PWA) de tradução por voz, frente a frente. O jeito da v1 fica: espera a pessoa acabar de falar e diz a
tradução em voz alta. No ar: https://bora-tradutor.pages.dev (Cloudflare Pages, conta Bora, projeto `bora-tradutor`).

- `site/` — o que se publica (index.html, app.js, app.css, sw.js, manifest, ícones, _headers, img/). Sem build.
- `site-v1/` — cópia do que estava no ar antes da v2 (só para comparar).
- `replica/recon.md` — engenharia reversa de 6 tradutores (= página `tradutor-reversa-2026-12-08` do livro).
- `replica/custos.md` — custo por minuto de cada modo; `replica/poupanca-como-ouve.md` — como o modo poupança ouve.
- `testes/` — `e2e_tradutor_v2.mjs` (servidor imitado, Chrome + WebKit), `e2e_tradutor_real.mjs` (servidor verdadeiro),
  `baixar_do_ar.mjs`, `icones.mjs`.

Dois modos:
- **Poupança** (por defeito, grátis e ilimitado): reconhecimento de voz e voz do próprio telemóvel; só a tradução de
  texto vai ao servidor (`ferramentas`, ação `traduzir`, modelo de texto barato). Vez a vez, com passagem automática.
- **Voz natural** (Gemini Live, 10 min grátis por dia por conta): token de uso único da função `ferramentas`.

Conta Bora obrigatória (bilhete do Bora App, código de 6 números ou email e senha). Servidor e contrato:
`docs/ferramentas/CONTRATO-SERVIDOR.md`, `supabase/functions/ferramentas`, `supabase/functions/ferramentas-pacote`.

## Publicar
Como a Professora: painel da Cloudflare no Chrome do perfil Bora → Workers & Pages → bora-tradutor → Criar implantação
→ zip do conteúdo de `site/` → Produção → Salvar e implantar. Conferir com `node web_professora/testes/conferir_no_ar.mjs`
adaptado ao endereço do tradutor (md5 igual em todos os ficheiros).
