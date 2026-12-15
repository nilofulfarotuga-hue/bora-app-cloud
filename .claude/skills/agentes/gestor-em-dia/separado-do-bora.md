# Em Dia e Bora: duas coisas separadas

Fonte: `livro-areas-em-dia-app`, `emdia-grupos-facebook`, `erros-aprendidos` (09/11), `prompt-organograma-agentes-2026-12-15` (cobrador:
"Bora e Em Dia separados").

## O que é separado
- Projeto Supabase: o Em Dia tem o seu (`em-dia`). Fica na mesma organização que o Bora, por isso a quota grátis é partilhada: se esgotar, param os dois.
- Repo: `em-dia-app`. Pacote: `pt.emdia.app`. Pasta no PC: `em_dia`. Nunca misturar com `bora_app`.
- Marca: publicações do Em Dia não levam a marca Bora (09/11). Mensagem aos colegas: "usei e gostei", sem dizer que é dele (01/10).
- Contas e papéis do contabilista no fim do mês: Bora e Em Dia separados (bloco 2 da missão do organograma).
- Listas de grupos do Facebook: Bora só distrito da Guarda; Em Dia lista nacional (Lisboa, Zona Centro, Castelo Branco, outros). O robô do Bora nunca usa a lista do Em Dia (15/11).

## O que é partilhado
- O domínio `boraguarda.com` (subdomínios do Em Dia) e a conta Cloudflare do Danilo.
- O bot de avisos do Telegram (aviso de conta nova sai pelo mesmo bot).
- O perfil pessoal do Danilo no Facebook, que também administra a página do Bora. Por isso o ritmo é de pessoa: 4 por dia no máximo, parar ao 1.º aviso.
- A organização no Supabase (quota) e o livro do Danilo.

## Regras
- Pedido em que a palavra "Endia", "ND" ou "a outra app" aparece é do Em Dia. Na dúvida, perguntar à Claude.ai (`hermes_perguntar`).
- Dados de clientes do Bora no Em Dia, ou o contrário: nenhuma fonte escrita autoriza. Por prudência não se cruzam; POR CONFIRMAR (Claude.ai).
- Zonas protegidas do Bora (dispatch, preços, carteiras, RLS) não têm nada a ver com o Em Dia; não são tocadas daqui.
- Ordem de publicar nos grupos: tem de ir escrita diretamente no prompt do executor, com o nome do Danilo, a data e "PODE PUBLICAR ... no grupo X". Só num ficheiro, o filtro de segurança recusa (09/11).
- Lançar no PC como utilizador `danil`, não `hermes`, em segundo plano (09/11). POR CONFIRMAR se ainda é assim.

## Se há conflito
O que o Danilo disse para o Bora não vale automaticamente para o Em Dia e vice-versa. Pergunta à Claude.ai antes de aplicar.
