#!/bin/sh
# 17/12/2026 (equipa-reforco b6): videos e capturas do navegador dos agentes com mais de 7 dias apagam-se.
find /opt/data/videos -maxdepth 1 -type f \( -name "*.webm" -o -name "*.png" -o -name "*.json" \) -mtime +7 -delete
find /opt/data/videos -maxdepth 1 -type d -name ".a-gravar-*" -mmin +60 -exec rm -rf {} +
