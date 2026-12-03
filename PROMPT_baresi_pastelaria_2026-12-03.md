# Missão baresi-pastelaria — 03/12/2026

MOTOR: Opus 5.5 (claude-opus-5-5)
PORTA: Claude Code no PC do Danilo (Controlo Remoto, "bora-app-cloud · Danilo"). Precisa do PC por causa da pasta `bora-site` (C:\BoraLocal\projetosflutter\bora-site), do token da Cloudflare e do Chrome com as contas da Bora. Ramo novo `ai/2026-12-03-baresi` a partir de `autonomous-night-2026-04-29`.
e2e_log: fluxo `baresi-pastelaria-2026-12-03`, um passo por bloco (estado + prova).

Primeiro, invoca o orquestrador CEO-AI em `.claude/skills/ceo-ai/` e segue `protocolo-missao-bora`. Lê `CLAUDE.md`, `business_rules.md`, a skill `.claude/skills/site-premio/SKILL.md` inteira (é o manual desta missão), `.claude/skills/frontend-design/SKILL.md` e o pacote da Farmácia Rêgo em `.claude/.ai/missoes/farmacia-rego-2026-11-23/`, que é o modelo a copiar (loja escondida + site de oferta + pacote pronto a enviar).

Limites desta missão:
- Não mandas mensagem a ninguém. Quem fala com a Shirley é a Claude.ai.
- Não mexes em preços, comissões nem no modelo de dinheiro. Os preços que estão na loja são provisórios e quem os troca é a Claude.ai, quando a Shirley mandar os dela.
- Não escreves IBAN, NIF nem dados fiscais em lado nenhum.
- A loja continua escondida (`so_lista_permissao` e `coming_soon` ligados).
- O site fica com `noindex` até ela aprovar.
- Se encontrares outro erro pelo caminho, regista-o no relatório e no e2e_log; não o corrijas calado.

## Porque esta missão existe

A Shirley vai abrir na Guarda a pastelaria brasileira dela e quer entrar no Bora. Instagram: https://www.instagram.com/baresi_pastelaria/ (30 publicações, ~457 seguidores). O logótipo diz "Baresi Pastelaria"; nas legendas ela escreve "Barese Pastelaria Brasileira". Usa "Baresi" (o do logo) e regista a dúvida no pacote.

O Danilo quer a loja dela montada e um site de oferta premium, "o melhor que já fizemos": personalizado, com detalhes, com as melhores fotos e com comentários verdadeiros dos clientes.

## O que a Claude.ai já fez (03/12, 21:15, por MCP)

- Loja `baresi-pastelaria-guarda` criada. É parceira com os 15% pagos pelo cliente (`partner_commission_billing='client'`, app = balcão ÷ 0,9 × 1,05, igual à Boom e à Jyosmi). Está escondida (`so_lista_permissao=true`, `coming_soon=true`, "Abre em breve na Guarda") e as duas contas do Danilo estão em `loja_lista_permissao`.
- A morada está como "Guarda (morada da loja a confirmar)", com o ponto no centro da Guarda (provisório).
- Há 11 produtos com `preco_provisorio=true` e `needs_photo=true`, ainda sem foto:
  - Bolos: Morango com Leite Ninho, Chocolate, Merengue com Frutos Vermelhos, Floral.
  - Bolos de festa (encomenda): Aniversário Temático, Casamento.
  - Doces: Brownie, Tartelete de Leite Ninho com Morango, Caixa de Brigadeiros.
  - Salgados: Coxinhas, Caixa de Salgados Sortidos.

## Bloco 1 — Fotos verdadeiras na loja do Bora

- Abre o perfil público no Chrome do PC (perfil da Bora) como um visitante normal e guarda as imagens originais (as maiores que o Instagram mostra) do logótipo e das publicações. Não uses a API interna do Instagram nem ferramentas de raspagem.
- Escolhe a melhor foto de cada produto:
  - Brownie (03/12).
  - Bolo de ursinhos (03/12) para o Aniversário Temático; o unicórnio "Maria Liz" pode servir de 2.ª.
  - Bolo floral (29/11).
  - Salgados (24/11).
  - Tartelete de Leite Ninho com Morango (23/11).
  - Mesa de doces com merengue e brigadeiros (20/11).
  - Fatia de pão de ló com morango (17/11).
  - Bolo de chocolate com morangos (17/11).
  - Naked cake de casamento (publicações mais antigas).
- Fotos com pessoas: só a própria Shirley; ninguém mais (lição da Mister Navalha, 03/10). As fotos não se editam nem se geram por IA. Só se recortam e comprimem.
- Sobe as fotos para o Storage `restaurant-assets/baresi-pastelaria-guarda/` e preenche:
  - `restaurants.photo_url` (logo), `cover_url`, `hero_image_url` e `gallery_urls`;
  - `products.photo_url`, com `image_source` = "Instagram @baresi_pastelaria (dona), <data do post>" e `needs_photo=false`.
- Se faltar foto para um produto, usa a mais parecida da mesma conta e regista qual foi.
- Pronto quando: um SELECT mostra o logo, a capa e os 11 produtos com foto a abrir (HTTP 200).

## Bloco 2 — Contas de teste e prova da loja

- Como na Rêgo, cria duas contas, ambas com a palavra-passe 123456:
  - `baresiteste@bora.app`: dona da loja (parceiro).
  - `baresicliente@bora.app`: cliente.
- As duas entram na `loja_lista_permissao`.
- Prova na app web (app.boraguarda.com) que:
  - o cliente vê a loja e os produtos com foto;
  - o parceiro vê os pedidos, o menu e o horário;
  - para quem não está na lista, a loja não aparece.
- Faz um pedido de teste em dinheiro, sem chamar estafetas reais. Depois cancela-o e confirma que nada ficou a dever.
- Painel admin: confirma que a loja aparece e se edita lá. Se não aparecer, regista.

## Bloco 3 — Site de oferta premium: baresi.boraguarda.com

Segue o funil de 6 passos da skill `site-premio`, sem saltar nenhum.

**Classificador.**
- Objetivo: encomendar pelo Bora e mostrar o trabalho dela para festas.
- Público: famílias e noivas da Guarda, muitos brasileiros, mas também portugueses mais velhos.
- Dono: oferta grátis.
- Nível: 2, a puxar para 3 no acabamento.

**Referências.**
- A referência nº 1 é o próprio Instagram dela: o site tem de ganhar dele no teste dos 3 segundos.
- Depois, 3 referências do mundo de pastelarias e confeitarias premium (Awwwards, Pinterest "layout site confeitaria", e as melhores pastelarias brasileiras em Portugal).
- Guarda as capturas em `referencias/`. Escreve o design system (os 9 pontos) e o prompt longo antes de qualquer HTML.

**Identidade.**
- Sai do logo dela: dourado sobre fundo quente, letra manuscrita.
- Juntam-se os tons das fotos: rosa-velho da fachada de madeira, creme do chantilly, castanho do chocolate e vermelho dos morangos.
- Nada de cara de IA:
  - nada de gradiente roxo nem de emojis a fazer de ícone;
  - nada de secções todas iguais e centradas;
  - nada de textos genéricos.

**Conteúdo.** Só factos dela; nada inventado.
- Herói com foto ou vídeo real.
- A história do sonho, contada a partir das legendas dela: o espaço novo, "a mão do Senhor fez isso", a gratidão. A fé faz parte da marca dela; põe-na com delicadeza, sem sermão.
- Os bolos, cada um com a descrição real das legendas.
- "Para a sua festa": aniversários temáticos, casamentos e mesas de doces e salgados. Encomenda por medida.
- Doces e salgados.
- Galeria grande com hover.
- "Em breve no espaço": pastel brasileiro, café e mesa para comer na hora. São planos dela que o Danilo contou; marca-os como "em breve".
- Comentários verdadeiros: escolhe 4 a 6 comentários reais das publicações que falem do produto. Exemplos: "Que delícia estava! Já preciso encomendar o de dezembro", "Meu Deus que perfeição", "Ansiosa para a inauguração". Mostra só o nome próprio e a inicial, nunca o @. Não alteres as palavras, a não ser cortar.
- Contactos: o Instagram com ícone clicável.
- Livro de reclamações eletrónico (regra 5c da skill).
- Faixa "Peça pelo Bora".

**Preços.** O site NÃO mostra preços enquanto forem provisórios. Os produtos levam "ver preço na app".

**Botões.** Dois, com o mesmo peso: "Descarregar a app" (Play Store, e App Store ao lado) e "Pedir pelo site" (app.boraguarda.com). Cada um leva a linha curta da skill por baixo. O WhatsApp dela não entra: ainda não temos o número da loja.

**Vídeo obrigatório.**
- Se houver reels na conta, usa um.
- Senão, monta um de 10-15 s com as fotos reais e movimento suave (ffmpeg / Bora Studio, grátis), com poster real.
- Liga `muted`, `autoplay`, `playsinline` e esconde os controlos no telemóvel.
- O vídeo fica em `assets/`, não em base64. Confirma que entra na lista branca do `deploy-cloudflare.sh`.

**Técnico.**
- Pasta: `bora-site/sites-parceiros/baresi-pastelaria/`, com o `PUBLICAR.md` como na Rêgo.
- Entrega favicon, OG image, sitemap, robots, 404 e `noindex`.
- Testa com "reduzir movimento" ligado e desligado.
- Publica por wrangler no subdomínio `baresi.boraguarda.com` (vê o `DOMINIOS.md`).
- Audita uns segundos depois do deploy.

**Segunda ronda, obrigatória.** Devolve ao prompt o site v1 com as capturas, melhora e passa o fiscal da skill (grelha 0-100). Mete as capturas lado a lado com o Instagram dela e com a referência nº 1 do mundo.

**Pronto quando:**
- `https://baresi.boraguarda.com/` responde 200, com noindex;
- abre bonito no telemóvel e no computador (capturas guardadas);
- o vídeo toca no telemóvel;
- os dois botões levam aos sítios certos;
- a nota do fiscal está registada no e2e_log.

## Bloco 4 — Pacote pronto a enviar

Escreve `.claude/.ai/missoes/baresi-pastelaria-2026-12-03/PACOTE-PARA-ENVIAR.md`, no modelo da Rêgo. Leva:
- o texto curto em PT-PT para a Claude.ai mandar à Shirley, com o link do site e as contas de teste com os passos;
- os links das capturas no Storage: app, loja, painel do parceiro, site no telemóvel e no computador;
- as notas que não vão para ela.

Lista o que falta pedir à Shirley:
- os preços de balcão de cada produto;
- a lista do que vai vender, com o pastel brasileiro e os tamanhos dos bolos;
- a morada da loja e o horário;
- o número da loja;
- confirmar "Baresi" ou "Barese".

## Fecho

- Junta o código ao ramo `autonomous-night-2026-04-29` e faz `git push origin autonomous-night-2026-04-29`.
- O repo `bora-site` faz commit local, como de costume.
- Se mexeres em código da app, publica nas 3: Play Store, Apple e web. O versionCode quem sobe é o CI.
- Relatório final curto, em português simples: "fiz isto, falta isto", mais a lista de outros erros encontrados.
- Só no fim de tudo, depois do relatório: corre `/ctx doctor` e `/ctx stats`.
