[MODELO: OPUS]

ORDEM ÚNICA — VÍDEO DOS COMERCIANTES NOS GRUPOS, JÁ (04/12/2026, missão grupos-e-video-04-12)

O Danilo aprovou o vídeo às 18:27 ("Publica") e o Claude.ai ligou `video_comerciantes_aprovado = sim`.
Ordem do Claude.ai: publicar JÁ, como PÁGINA "Bora App Guarda", até 6 grupos hoje, 20 minutos entre
publicações. Decide sozinho, não perguntes nada a ninguém. Não peças nada ao Danilo.

## Antes de tudo (2 minutos)
1. RAM: `(Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes`. O Chrome já está aberto:
   usa UM separador só, não abras outros. Se a RAM descer abaixo de 150 MB, espera 1 minuto e volta a medir.
2. Lê em `orquestracao/ordens-fixas/_COMUM.md` só as secções "REGRA SÓ-GUARDA", "Como se publica num
   grupo" e o ponto 2 de "VOZ HUMANA" (trocar o perfil para a página). Não leias o resto.
3. Usa o Chrome pessoal 5b260cdd (tem a sessão do Facebook). Troca o perfil para a página:
   menu da conta (canto superior direito) > "Bora App Guarda". Confirma no ecrã que estás como a página.

## A peça (igual em todos)
- Vídeo: `C:\BoraLocal\Desktop-PC-antigo\ferramentas\Bora-video-comerciantes-v1-grupos.mp4` (3,06 MB, 30 s).
- Texto, exatamente assim:
  `Tem um restaurante ou loja na Guarda? O Bora monta a sua loja na app, sem custos para começar. Nós entregamos em casa do cliente. Fale connosco no WhatsApp 937 501 673 · boraguarda.com`

## Os grupos, por esta ordem (para ao chegar a 6 publicações feitas)
1. Guarda - Tudo o que é vendas — https://www.facebook.com/groups/726513459379004 — id `guarda-tudo-vendas`
2. vendas online na guarda — https://www.facebook.com/groups/5191320087614849 — id `vendas-online-na-guarda`
3. Emprego Guarda — https://www.facebook.com/groups/224703320965646 — id `emprego-guarda`
4. OLX Guarda — https://www.facebook.com/groups/511781988466174 — id `olx-guarda`
5. venda trocas negócios da Guarda — https://www.facebook.com/groups/354081722488155 — id `venda-trocas-doacoes-guarda`
6. Negócios - Guarda — https://www.facebook.com/groups/negociosguarda — id `negocios-guarda`
   (antes, filtro só-Guarda: `ssh -o BatchMode=yes -i ~/.ssh/id_ed25519_vps root@srv1786862.hstgr.cloud 'docker exec -u hermes -w /opt/data/social hermes-agent-fvnc-hermes-agent-1 python3 grupos_filtro_guarda.py "Negócios - Guarda" ""'` tem de dizer OK)
7. Reserva se algum acima falhar: Comunidade Renascer — https://www.facebook.com/groups/955217437404988 — id `comunidade-renascer-guarda`
8. Reserva: Publicidade da guarda — https://www.facebook.com/groups/1181832526368766 — id `publicidade-da-guarda`

NÃO publiques em Comércio local | Guarda, Comércio Rua António Sérgio nem Negocios na guarda: já têm
publicação nossa pendente de hoje (regra: não empilhar). Ficam para amanhã.

## Como publicar cada um
1. `navigate` para o link. Confirma que estás como a página (a foto/nome da caixa "Escreve algo..." é a do Bora).
   Se a página não for membro ou não houver caixa de escrever: regista `pagina_nao_entra` (ver abaixo) e passa ao seguinte.
2. Abre a caixa, anexa o vídeo com `file_upload` no input de ficheiro da janela de criar publicação (é o segundo
   input; aceita vídeo). Espera o carregamento acabar (a barra/miniatura do vídeo pronta), com screenshot.
3. Clica no texto (coordenadas do screenshot novo, ou `ref`), escreve o texto, screenshot, confirma, Publicar.
4. Se ficar mais de 5 minutos em "A publicar" sem progredir: fecha a janela sem publicar e usa a RESERVA DA API:
   `ssh -o BatchMode=yes -i ~/.ssh/id_ed25519_vps root@srv1786862.hstgr.cloud 'docker exec -u hermes hermes-agent-fvnc-hermes-agent-1 bash /opt/data/scripts/publicar-video-comerciantes-pagina.sh'`
   (publica o vídeo inteiro na página UMA vez e devolve o link; correr outra vez devolve o mesmo link).
   A partir daí, em cada grupo publica o TEXTO + o link do vídeo da página na última linha (o Facebook mostra o vídeo).
5. Verificar: recarrega o grupo e procura "monta a sua loja" no texto da página.
   - Visível → NO AR. Abre o teu post e guarda o link `/posts/<id>/` (confirma que é o nosso, não o de outra pessoa).
   - "Aprovação de administrador pendente" / "enviada para os administradores" → PENDENTE.
6. Regista, sempre, as duas coisas:
   a) Na VPS (atualiza o estado do grupo):
      `ssh -o BatchMode=yes -i ~/.ssh/id_ed25519_vps root@srv1786862.hstgr.cloud 'docker exec -u hermes -w /opt/data/social hermes-agent-fvnc-hermes-agent-1 bash -c "TZ=Europe/Lisbon venv/bin/python grupos_rotacao.py resultado --grupo <id> --como <no_ar|pendente|pagina_nao_entra> --url <link> --video --nota video-comerciantes"'`
   b) No e2e_log (Supabase ojykpzwqrtusfeakzrna, MCP execute_sql):
      `insert into e2e_log (fluxo,passo,estado,detalhe,device,run_id) values ('divulgacao-comerciantes','grupo-<id>-video','<ok|pendente|falhou>','04/12 HH:MM <nome do grupo>: <NO AR|PENDENTE|...> como pagina Bora App Guarda, link <url>','pc-executor','grupos-e-video-04-12');`
      `ok` = está visível no grupo. `pendente` = à espera do admin. `falhou` = não saiu (diz porquê).
7. Espera 20 minutos antes da publicação seguinte (Bash: `sleep 590` duas vezes, cada uma com timeout 600000).
   Usa a espera para nada mais (poupa RAM).

## Aviso do Facebook
Ao primeiro aviso de spam, limite, bloqueio ou restrição: PÁRA TUDO, não tentes outra vez, e corre
`ssh ... 'docker exec -u hermes -w /opt/data/social hermes-agent-fvnc-hermes-agent-1 bash -c "venv/bin/python grupos_rotacao.py aviso \"<texto literal>\""'`
(baixa o tecto do dia para 5 e trava o dia) e `ssh ... '/opt/data/scripts/gritar.sh "<texto literal>"'`.

## Fecho
1. Volta a pôr o perfil "Danilo Silva" (menu da conta) e confirma no feed ("Em que estás a pensar, Danilo?").
   Fecha o separador que abriste.
2. Uma linha no e2e_log: fluxo `divulgacao-comerciantes`, passo `video-grupos-fecho-2026-12-04`, estado `ok`,
   detalhe: quantos NO AR e quantos PENDENTES, por nome, com os links, e o que ficou para amanhã.
3. Resposta final: RESULTADO curto em PT-BR com a mesma lista.
