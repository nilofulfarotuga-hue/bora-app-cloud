# Disco e memória da VPS

Medir sempre antes de falar: `df -h /`, `du -sh /opt/data/* | sort -h | tail`, `free -m`, `uptime`.

Regenerável (pode limpar dentro de /opt/data, com mais de 14 dias): `cache/`, `audio_cache/`, `image_cache/`,
registos `*.log` rodados, `tmp/`. Ficheiros `.bak-*` de configuração NÃO são regeneráveis: são a volta atrás de
consertos (há dezenas de `SOUL.md.bak*` e `config.yaml.bak*`); só se arquivam com ordem do Claude Code.

Pesos conhecidos: `state.db` de cada perfil (o da torre tem ~135 MB), `emerson.log.jsonl` (~2 MB),
`despachante.log.jsonl` (~1 MB). Rodar registos é proposta ao Claude Code, não apagar.

Relatório: "Disco X% (Y GB livres), memória Z MB livres, o que mais pesa é ..., limpei ... (N MB)".
