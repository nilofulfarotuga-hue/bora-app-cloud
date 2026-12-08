# Agente de consultas do WhatsApp — instalar no PC (08/12/2026)

Missão `robos-sabem-tudo-2026-12-08`, adendo 1, escada c). O robô do WhatsApp (voz-cerebro v23, ferramenta
`consultar_agente`) põe na fila `wa_consultas_agente` o que não sabe. O `agente_consultas.py` corre no PC, pega
em cada pergunta, chama o Claude Code sem janela (`claude -p`, pelo plano do Danilo, nunca crédito da API) só a
ler, e a resposta sai sozinha na mesma conversa pela `whatsapp_saida` que o `servidor_cerebro.py` já esvazia.
Passados 3 minutos sem resposta, a base avisa a equipa e manda à pessoa uma frase honesta (cron
`wa-consultas-agente-prazo`, de minuto a minuto).

## Passos (quem instala: Claude Code no PC; o Danilo não faz nada)

1. Trazer os ficheiros novos para a pasta do servidor do WhatsApp:
   `C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja\` recebe `agente_consultas.py` e
   `cerebro\voz_cerebro.py` + `cerebro\agente.py` (do ramo `ai/2026-12-08-robos-sabem-tudo`, depois de juntado).
   Reiniciar o `servidor_cerebro.py` (o `guardiao-cerebro.ps1` volta a arrancá-lo).
2. Confirmar que o `claude` está no PATH e com sessão do plano:
   `claude -p "responde só ok" --output-format json` tem de devolver `"result":"ok"` sem pedir login.
   O script tira a `ANTHROPIC_API_KEY` do ambiente antes de chamar o `claude`.
3. (Recomendado) Dar ao agente o Supabase em modo só leitura: variável de utilizador `SUPABASE_ACCESS_TOKEN`
   com um token pessoal do Supabase (`setx SUPABASE_ACCESS_TOKEN <token>` numa consola nova; nunca em ficheiro).
   Sem ela o agente lê só o repo e o livro público (que o script lhe passa). Com ela entra o MCP oficial com
   `--read-only`; nenhum outro conector do PC entra (`--strict-mcp-config`).
4. Se o repo não estiver em `C:\BoraLocal\projetosflutter\bora_app` nem em
   `C:\Users\danil\Desktop\projetosflutter\bora_app`: `setx BORA_REPO <pasta do repo>`.
5. Prova a seco (fila vazia): na pasta do passo 1,
   `C:\Users\danil\AppData\Local\Programs\Python\Python312\python.exe agente_consultas.py --uma`
   → tem de imprimir `{"evento": "fila-vazia", ...}`.
6. Tarefa agendada (arranca ao entrar e volta a tentar de 5 em 5 minutos; o trinco na porta 8791 impede duas
   cópias), numa consola PowerShell:

   ```powershell
   $dir = 'C:\BoraLocal\Desktop-PC-antigo\ferramentas\whatsapp-loja'
   $py  = 'C:\Users\danil\AppData\Local\Programs\Python\Python312\pythonw.exe'
   $acao = New-ScheduledTaskAction -Execute 'cmd.exe' -Argument "/c `"$py`" agente_consultas.py >> agente-consultas.log 2>&1" -WorkingDirectory $dir
   $t1 = New-ScheduledTaskTrigger -AtLogOn
   $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date) -RepetitionInterval (New-TimeSpan -Minutes 5)
   $cfg = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Days 0) -StartWhenAvailable
   Register-ScheduledTask -TaskName 'Bora-AgenteConsultas' -Action $acao -Trigger $t1,$t2 -Settings $cfg -Force
   Start-ScheduledTask -TaskName 'Bora-AgenteConsultas'
   ```

7. Prova a sério (sem mandar nada a ninguém): pela ferramenta do Supabase,
   `insert into wa_consultas_agente (conversa, numero, pergunta, teste) values ('prova-pc', '351931992662', 'A Bora entrega em Celorico da Beira?', true);`
   Em menos de 3 minutos a linha tem de ficar `estado='respondida'` com `resposta` preenchida
   (`teste=true` nunca vai para a `whatsapp_saida`). Ver também `agente-consultas.log`.
8. Só depois da prova do passo 7: LIGAR a escada. Nasce desligada (`whatsapp_settings.wa_consultar_agente_ligado =
   false`): desligada, o robô não promete "vou confirmar" e passa à equipa como antes (as provas com `teste:true`
   passam por cima do interruptor). Liga-se no painel, Clientes > "Perguntas ao agente (WhatsApp)", ou pela base:
   `update whatsapp_settings set value='true'::jsonb, updated_at=now() where key='wa_consultar_agente_ligado';`
9. Registar no e2e_log (fluxo `robos-sabem-tudo-08-12`, passo `agente-consultas-instalado`) com o SELECT da prova.

## O que o agente pode e não pode

- Só lê: `Read`, `Grep`, `Glob` no repo e o Supabase `--read-only`. `Edit`, `Write`, `Bash`, `WebFetch` e
  subagentes estão proibidos na chamada.
- Regras da resposta no próprio prompt: PT-PT curto de WhatsApp; só factos vistos numa fonte; dinheiro nunca
  (passa à equipa); nada de dados de outras pessoas nem internos; não diz que é o Claude; TVDE fechado; inclui a
  página do livro `robos-o-que-nao-pode-2026-12-08`.
- Pode ficar com a conversa até 15 minutos (`assumir_min`): nesse tempo o robô não responde e cada mensagem nova
  da pessoa entra na fila para o agente.
- Falhou ou não tem a certeza: manda a frase honesta e avisa a equipa (porteiro, URGENTE).
