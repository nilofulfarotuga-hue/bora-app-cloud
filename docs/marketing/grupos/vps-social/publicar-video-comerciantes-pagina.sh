#!/usr/bin/env bash
# publicar-video-comerciantes-pagina.sh -- RESERVA do video dos comerciantes.
#
# Escrito 2026-12-04, missao grupos-e-video-04-12. Ordem do Claude.ai (18:3x):
# "se o video nao subir pelo navegador usa a API da Meta na VPS para o por na
# pagina e partilha-o nos grupos". Publica o video INTEIRO na pagina Bora App
# Guarda (mesmo caminho do social-reel.sh: POST /<pagina>/videos) e imprime o
# link do post, que a sessao do Chrome depois partilha nos grupos como pagina.
#
# Uma vez so: o id fica em videos/.comerciantes-pagina-id; correr outra vez
# devolve o mesmo link sem voltar a publicar.
# Corre DENTRO do contentor: docker exec -u hermes hermes-agent-fvnc-hermes-agent-1 bash <este>
set -u
BASE=/opt/data/social
VIDEO=$BASE/videos/Bora-video-comerciantes-v1.mp4
FEITO=$BASE/videos/.comerciantes-pagina-id
LOG=$BASE/log.md
STAMP=$(TZ=Europe/Lisbon date +%Y-%m-%dT%H:%M:%S%z)
set -a; . /opt/data/.env; set +a
G=https://graph.facebook.com/${META_GRAPH_VERSION:-v21.0}; AUTH=(-H "Authorization: Bearer $META_PAGE_TOKEN")
# Prova: le de volta da Meta se o video esta publicado e processado (o 200 do
# envio nao prova nada). Corre-se com --verificar, ou sozinho depois de publicar.
verificar() {
  curl -sS --max-time 60 "${AUTH[@]}" "$G/$1?fields=published,status,permalink_url,length" \
    | jq -c '{published, estado: .status.video_status, link: .permalink_url, segundos: .length, erro: .error.message}'
}
if [ -s "$FEITO" ]; then
  echo "JA_PUBLICADO https://www.facebook.com/$(cat "$FEITO")"
  [ "${1:-}" = "--verificar" ] && verificar "$(cat "$FEITO")"
  exit 0
fi
[ -f "$VIDEO" ] || { echo "ERRO sem $VIDEO"; exit 2; }
LEG=$(mktemp)
printf '%s\n' "Tem um restaurante ou loja na Guarda? O Bora monta a sua loja na app, sem custos para começar. Nós entregamos em casa do cliente. Fale connosco no WhatsApp 937 501 673 · boraguarda.com" > "$LEG"
J=$(mktemp)
curl -sS --max-time 600 -o "$J" -X POST "$G/$META_PAGE_ID/videos" "${AUTH[@]}" -F "source=@$VIDEO" -F "description=<$LEG" >/dev/null
VID=$(jq -r '.id // empty' "$J")
if [ -z "$VID" ]; then
  printf -- '- [%s] video-comerciantes pagina: FALHOU %s\n' "$STAMP" "$(cut -c1-200 "$J")" >> "$LOG"
  echo "ERRO $(cut -c1-200 "$J")"; exit 1
fi
printf '%s' "$VID" > "$FEITO"
printf -- '- [%s] video-comerciantes pagina: OK id=%s\n' "$STAMP" "$VID" >> "$LOG"
echo "PUBLICADO https://www.facebook.com/$VID"
verificar "$VID"
