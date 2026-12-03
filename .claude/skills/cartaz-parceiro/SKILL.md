---
name: cartaz-parceiro
description: "Cartazes, cartões de mesa e anúncios de um PARCEIRO novo do Bora (restaurante, loja, farmácia, barbearia). Método aprovado pelo Danilo a 02/12/2026 com o Jyosmi Sushi: arte de cinema no ChatGPT/Gemini a partir das fotos REAIS do parceiro, e por cima só logos, título e QR. Usar SEMPRE que entrar um parceiro novo ou ele pedir propaganda de um parceiro."
---

# Cartaz de parceiro (método aprovado)

> 02/12/2026 20:56, Danilo, depois de reprovar 4 ou 5 versões: "agora sim, ficou muito bonito, ficou show de bola…
> usar a skill sempre quando haver novos parceiros… é desse jeito aí que eu quero."
> Exemplo aprovado: Jyosmi Sushi (Guarda). As peças ficam em `exemplos/jyosmi/` deste ramo de histórico.

## O que reprova (já aconteceu, não repetir)

- Cartaz "plano" feito por nós (blocos de cor, fotos recortadas, Claude Design a desenhar a peça) → reprovado 29/10 e 02/12.
- Comida inventada ou banco de imagens. A comida tem de ser A DO PARCEIRO.
- Logo do parceiro na cor errada (o do Jyosmi é o disco PRETO, não branco).
- Texto ou faixas por cima da comida. A foto fica limpa; o texto vive na zona escura de cima e o QR em baixo.
- Tudo preto e sem luz. Escuro sim, mas com luz quente (dourado/âmbar) e cor na comida.

## Passo a passo

1. **Material real do parceiro** (nunca pedir fotos ao Danilo):
   - Facebook da loja → separador Fotos (perfil pessoal do Chrome, deviceId 5b260cdd…, está com sessão aberta);
     Instagram (sem sessão só mostra 1 publicação); site deles (WordPress: `/wp-json/wp/v2/media?per_page=100`
     lista todas as imagens com tamanho).
   - Escolher: 1 prato-estrela (a travessa mais bonita), 1 foto da fachada ou sala, e 1 peça de marca deles
     (para copiar cores, letra e adereços).
   - Logo oficial em alta. Se só houver a versão com morada/NIF, fazer a versão limpa em código (ver `logo` abaixo).
   - Captura no Chrome: abrir a foto no visualizador, `computer zoom` com `save_to_disk` e `scale: 1`
     (scale < 1 grava a imagem pequena). Copiar para `/home/claude/...` para poder anexar.

2. **Referências dos grandes** (passo 1 da skill `site-premio`): McDonald's, Burger King, Uber Eats, Glovo.
   Regra deles: um produto-herói grande, luz de estúdio, pouca letra, um só pedido de ação, logo pequeno.

3. **Arte no ChatGPT** (Chrome pessoal, chatgpt.com; o plano grátis dá poucas imagens por dia, uma chega):
   - Anexar as fotos com `file_upload` no input "Anexar fotografias" (ficheiros em /home/claude).
   - Colar o prompt com evento `paste` (DataTransfer) no `.ProseMirror`. `execCommand` não funciona.
   - Prompt longo em inglês: ver `prompt-arte-exemplo-jyosmi.txt`. Pontos obrigatórios: foto de cinema do
     PRÓPRIO prato da referência; vertical 2:3; 32% de cima escuro e calmo (título); 18% de baixo calmo (QR);
     paleta da marca do parceiro; SEM texto, logos, pessoas, mãos, bebidas.
   - Gerar também no Gemini (aspeto 3:4) e escolher o melhor. No Jyosmi ganhou o ChatGPT.
   - Tirar a imagem em tamanho real: sobrepor um `<div>` fixo com a imagem a 800 px CSS e capturar em 2 metades
     com `zoom` (cada metade 1000×750) e colar em Python.
   - Ampliar 3× com OpenCV FSRCNN (`opencv-contrib-python-headless<5`, modelo FSRCNN_x3.pb do GitHub Saafke)
     + nitidez leve. O EDSR é lento demais no servidor (25 min).

4. **Montagem em código** (`scripts/`): `compor.py` (funções), `a3.py`, `a4.py`, `mesa.py`.
   - Letra: Cinzel Bold (títulos, branco + dourado #D6B26A) e Montserrat (texto), do GitHub google/fonts.
   - Por cima da arte só: logo do parceiro com aro dourado, logo da Bora (fundo transparente), título curto que
     cria curiosidade, 1 linha de apoio, QR num cartão branco, e painel escuro desfocado atrás do texto de baixo.
   - Títulos usados no Jyosmi: A3 "A ARTE DO SUSHI / AGORA EM CASA" (continua a campanha de abertura deles);
     A4 "PEÇA O SEU SUSHI / PELO WHATSAPP"; mesa frente "LEVE O JYOSMI / PARA CASA"; verso "RESERVE A MESA /
     SEM TELEFONAR" (com a foto real da fachada à noite).
   - QR: app → `https://boraguarda.com/baixar?de=<parceiro>`; mesa → `?de=<parceiro>-mesa`;
     WhatsApp → `https://wa.me/351<número>?text=...` (número do parceiro, escrito por extenso ao lado).
   - Testar TODOS os QR nos ficheiros finais com `cv2.QRCodeDetector` antes de mostrar.

5. **Entregar**: uma folha de pré-visualização ao Danilo (as 4 peças lado a lado) e, quando ele aprovar,
   PDF RGB 300 dpi (A3 3508×4961, A4 2480×3508, mesa 1181×1181 com frente e verso no mesmo PDF).
   À gráfica A3 vão os PDF anexados pelo WhatsApp pessoal dele, com as quantidades na mensagem.

6. **Depois**: a mesma imagem-chave serve para o anúncio da Meta do parceiro (4:5 e 9:16) e para o post no
   Instagram da Bora marcando o parceiro, e para os grupos de Facebook da Guarda.

## Logo limpo (quando o oficial tem morada)

Capturar o PNG transparente sobre branco, converter traços escuros em branco sobre disco preto (#111), manter o
laranja, tapar a zona da morada dentro do círculo e redesenhar o anel fino. Ver o histórico do Jyosmi.
