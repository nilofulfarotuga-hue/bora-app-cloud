# Professora Bora v2 (08/12/2026) — por publicar

`site/` passou a v2: conta Bora obrigatória (Edge Function `ferramentas`, contrato em `docs/ferramentas/CONTRATO-SERVIDOR.md`),
várias línguas com progresso separado, mapa A0→C1, temas da vida real, 3 professoras (Sol/Aoede, Lia/Kore, Tomé/Puck),
revisão de hoje, medalhas, voz própria dia 1 vs agora, definições, ecrã das 3 saídas quando acabam os minutos.
Ficheiros: `index.html` (casca + ecrã da aula), `app.js` (tudo), `app.css`, `desenhos.js` (ilustrações SVG próprias),
`img/lista.json` + `img/PEDIDOS.md` (imagens opcionais por cima dos desenhos). `?simular=1` = servidor falso, só para testes.
Teste: `node web_professora/testes/e2e_professora_v2.mjs` (Chrome + WebKit, provas em `replica/provas/v2/`).

# Professora Bora v1 (missão professora-bora-2026-12-08)

App web (PWA) que ensina a FALAR outra língua só com a voz, também para quem não sabe ler.
No ar: https://bora-professor.pages.dev (Cloudflare Pages, conta Bora 6864b594…, projeto `bora-professor`).

- `site/` — o que se publica (index.html, manifest, sw.js, ícones, _headers). Sem build.
- `replica/recon.md` — engenharia reversa das 10 apps (= página `professora-bora-reversa-2026-12-08` do livro/Córtex).
- `replica/metodo.md` — o Método Bora (= página `professora-bora-metodo`).
- `replica/architecture.md` — arquitetura, custos, rotas.
- `replica/provas/relatorio-e2e.json` — resultado da prova final no ar (24/24).
- `testes/` — `e2e_professora.mjs` (Chrome real + Gemini Live a sério, microfone falso com um WAV),
  `teste_fn.mjs` (Edge Function), `conferir_no_ar.mjs` (md5 do que está no ar), `icones.mjs` (PNG a partir do SVG).
  O `frase.wav` do microfone falso faz-se no PowerShell com System.Speech (voz Zira: "Hello. My name is Danilo. Nice to meet you.").

Servidor: Edge Function `supabase/functions/professora-live` + migração `20261208210000_professora_bora.sql`.
Painel: "Professora Bora (línguas)" (`lib/screens/admin/admin_professora_screen.dart`).

## Publicar
O wrangler do PC só tem a conta pessoal. Publica-se pelo painel da Cloudflare no Chrome do perfil Bora:
Workers & Pages → bora-professor → Criar implantação → carregar um zip do conteúdo de `site/` → Produção →
Salvar e implantar. Depois `node testes/conferir_no_ar.mjs web_professora/site` (tem de dar IGUAL em tudo).

## Provas (08/12/2026, no ar)
Primeira pergunta falada, entrevista, save_profile, cartão com desenho, repetir, "como se diz", voz verdadeira pelo
microfone transcrita, botão Repetir, roleplay, rede a cair a meio (religa e continua), sem internet (avisa e volta
sozinha), parar com resumo e guardar (aparelho e servidor iguais), dia seguinte noutro navegador (não repete as
perguntas e começa pela revisão), consola sem erros. Não provado: Safari no iPhone (som pelo altifalante) e Android
real/emulador (RAM do PC).
