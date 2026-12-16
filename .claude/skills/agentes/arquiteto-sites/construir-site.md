# Construir um site (checklist de erros já pagos)

Cada linha veio de um erro real, nas páginas `livro-areas-metodo-sites` e `erros-aprendidos`. Datas entre parênteses.

## Antes de começar
- Há sim do cliente? Se não, só maquete curta feita pelo vendedor. Site inteiro antes do sim nunca.
- Ler a skill `site-premio` e o design system do nicho (repo `bora-site`, pasta `referencias/`).
- Uma sessão de cada vez por repositório de site.
- Pasta fixa em `projetosflutter` e `git` no mesmo dia (26/08).

## Durante
- Referência nº 1: o site atual do cliente. A maquete tem de ganhar-lhe à primeira vista (31/08).
- Imagens: fontes reais do cliente (Instagram, Facebook, site oficial). Nunca banco de imagens, nunca IA em retratos (27/08, 31/08).
- Cada imagem com origem registada. Confirmar que a pessoa da foto é mesmo essa pessoa (regra do sósia).
- Factos (resultados, datas, prémios) em duas fontes antes de publicar.
- Vídeo em `assets/` com caminho relativo e poster real; nunca base64. HTML self-contained com base64 só para imagens (28/08).
- Dois botões com o mesmo peso: "Descarregar a app" e "Pedir pelo site" (28/08).
- Um só link para o cliente; páginas interiores abrem de dentro do site (31/08).
- Material enviado pelo cliente entra todo; se não há lugar, cria-se o lugar (03/12).
- Notícia de imprensa entra com foto; ver o vídeo antes de escrever sobre ele (19/10, 30/10).

## Se o cliente é uma loja do Bora
Fotos e logo entram na base (`restaurants.photo_url`, `cover_url`, `hero_image_url`, `products.photo_url`) E no site.
A prova é um SELECT, não o site publicado (27/08, Goola).

## Antes de publicar
- Testar com `prefers-reduced-motion` ligado e desligado; `/diag.html` para o telemóvel do Danilo (02/09).
- Varrer todos os links ao mudar de domínio, não só canonical e sitemap (27/08).
- Confirmar que os ficheiros de vídeo passaram a lista branca do `deploy-cloudflare.sh`. Ficheiro acima de 25 MiB é recusado pelo Pages.
- Publicar a cópia filtrada, nunca a pasta em bruto. Publicação é do PC (token no `.env` do `bora-site`).
- Domínios: os sites de parceiros vivem em subdomínios de `boraguarda.com` (só lojas que já confirmaram). Os `.pages.dev` antigos não se desligam.

## Depois de publicar
- Esperar uns segundos e só então auditar (auditar em cima apanha a Cloudflare a meio e dá falso negativo).
- Provar com o conteúdo, não com o código 200. Linha no `e2e_log` com o que foi visto.
- Segunda ronda: devolver o prompt e o site e mandar melhorar. A v1 nunca é a boa.

## Casos especiais
- Guarda FC: esteve atrás de gate (24/08, só abria com ordem do Jai); lançamento marcado para 09/12 13:00 (diário de 09/12). Estado hoje: POR CONFIRMAR. Qualquer mudança passa primeiro pelo Danilo; só se publica a partir do PC (13/12).
- Jai (jaiagarwala.com, 4 línguas): nenhuma mensagem ao Jai a não ser que o Danilo mande (08/11).
