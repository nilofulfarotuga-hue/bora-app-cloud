# Método de sites (visto pelo arquiteto)

Fonte: `livro-areas-metodo-sites`, `livro-areas-mini-site-business`, `playbook-sites-e-landing` (radar, 08/12).
O manual completo e o fiscal visual estão em `.claude/skills/site-premio/SKILL.md` (repo): ler lá, não copiar para aqui.

## Funil de 6 passos
Referência (primeiro o site atual do cliente) -> design system -> prompt longo -> construir -> imagens reais -> segunda ronda.
Nenhum passo se salta. A v1 nunca é a boa.

## Antes de tocar em código: 3 respostas
Objetivo do site; público (mais velho ou digital); orçamento e dono. A saída é o nível e a lista de blocos.
Regra do público: prémio não é mais efeitos. Para público mais velho: letras maiores, um só botão, zero animação que esconda informação.

## Níveis
1 essencial (uma página, um botão); 2 profissional (padrão dos mini-sites); 3 prémio (cliente que paga); 4 sistema (login, base, pagamento).

## Regras de mini-sites de presente (23/08)
Grátis para o cliente. O botão é "encomendar pelo Bora App", nunca "pelo WhatsApp". O WhatsApp do cliente só discreto no rodapé.
Destinos: Android para a Play Store; iPhone e computador para o registo no site (app.boraguarda.com).

## Entrega mínima
Favicon, imagem OG, sitemap, robots, página 404, vídeo em `assets/`, e QR se houver parede de loja.

## Do radar (08/12, sugestões, não regras do Danilo)
Astro ou um só HTML, GitHub mais Cloudflare Pages (grátis). Bibliotecas de componentes para fugir ao "ar de IA".
Auditoria de SEO com o plugin aberto claude-seo: o relatório pode servir de isco grátis, a usar primeiro no site do Em Dia.
Copiar o movimento de uma animação, nunca logótipos, textos ou imagens de terceiros.

## Divisão de trabalho
Vender e negociar: `vendedor-servicos`. Arte e impressos: `designer`. Vídeo dos sites: motor do Bora Studio, nunca serviço pago (31/08).
Vídeo no PC: ver `agentes/estudio/` (o Studio está em pausa desde 27/11).
