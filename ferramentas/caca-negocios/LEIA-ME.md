# Caça-negócios (Apify)

Traz até 30 negócios de um nicho na Guarda (nome, telefone, nota, avaliações, site) e marca os que não têm site, só têm
redes ou têm o site partido. Vê-se no painel, em **Leads de negócios**. Nunca envia mensagens.

1. A Claude.ai aplica `supabase/migrations/PROPOSTA_20261215_a9_leads_negocios.sql`.
2. `APIFY_TOKEN` (conta grátis, sem cartão) nas variáveis de ambiente do utilizador. Nunca num ficheiro do repositório.
3. `python ferramentas/caca-negocios/caca_negocios.py "cabeleireiro" --seco`, ver o CSV, e depois sem `--seco`.

O ligador MCP vai no `.mcp.json` do projeto (fora do git porque tem chaves), com a variável e não com o valor:

```json
"apify": { "type": "http", "url": "https://mcp.apify.com", "headers": { "Authorization": "Bearer ${APIFY_TOKEN:-}" } }
```

"Partido" vem de um teste automático: abrir o site à mão antes de o dizer ao dono.
