# Robô do Facebook e Instagram da Bora — como instalar

Missão `robo-facebook-2026-12-14`. Responde, como a página **Bora App Guarda**, a mensagens do Messenger, comentários
da página, comentários nos grupos e (se a conta estiver associada) mensagens e comentários do Instagram. Cada passo fica
no `e2e_log` (fluxo `robo-facebook-2026-12-14`). Cada mensagem fica na tabela `redes_bora_mensagens`, que aparece no
painel admin em **Conversas ao vivo → Facebook e Instagram**.

## As três peças

1. **O cérebro** é a Edge Function `voz-cerebro` com `canal: "facebook"`, a mesma do robô do WhatsApp. Usa crédito
   da API: Haiku nas perguntas simples e Sonnet nas complexas (`voz_redes_motor_simples` / `voz_redes_motor_complexo`).
   As regras da resposta estão em `supabase/functions/voz-cerebro/facebook.ts`.
2. **A porta da API (VPS)**, `robo_vps.py`. Responde aos comentários nas publicações da página e, se o token e a app
   deixarem, ao Messenger e ao Instagram. Corre de 2 em 2 minutos.
3. **A porta do navegador (PC)**: a extensão `vigia-facebook-bora` e o `servidor_facebook.py`, na porta 8793. Lê a caixa
   de entrada do Business Suite no Chrome pessoal. É esta porta que trata os comentários nos grupos (a API de grupos
   acabou em 2024). Também trata o Messenger e o Instagram enquanto a app da Meta estiver em modo de desenvolvimento.

Partilham o `nucleo.py`, que regista a mensagem, passa pelos filtros (robô e canal ligados, spam, limite por hora),
pergunta ao cérebro e guarda a resposta como `pendente-envio`. Uma resposta só passa a `confirmado` depois de ser
**vista** na página.

## 1. Base de dados e cérebro (Claude.ai, fora das horas dos pedidos)

- Aplicar `supabase/migrations/PROPOSTA_20261214_robo_facebook.sql`. Cria a tabela, as definições `voz_redes_*`
  e a RPC `admin_redes_definir`. Depois de aplicada, mudar o nome do ficheiro para o carimbo da hora.
- Voltar a publicar `voz-cerebro`, apontando o carregador para o commit que tem `facebook.ts`.

## 2. VPS

```bash
mkdir -p /opt/robo-facebook && cp nucleo.py robo_vps.py /opt/robo-facebook/
```

O token da página (`META_PAGE_TOKEN`) e as chaves do Supabase já estão em `/opt/data/.env` e `/opt/data/cofre/`, e o
robô lê-os de lá. Não se cria nenhum ficheiro de segredos novo.

```bash
cd /opt/robo-facebook && python3 robo_vps.py --diagnostico
```

O diagnóstico verifica as permissões do token, se há conta do Instagram associada e o que cada canal consegue, e
escreve o resultado no `e2e_log` (passo `bloco0-token-meta`). Ao 3.º erro seguido da Meta, pára.

```bash
cd /opt/robo-facebook && python3 robo_vps.py --ensaio
```

```bash
( crontab -l 2>/dev/null; echo '*/2 * * * * cd /opt/robo-facebook && flock -n /tmp/robo-fb.lock timeout 110 python3 robo_vps.py >> /var/log/robo-facebook.log 2>&1' ) | crontab -
```

## 3. PC (Chrome pessoal 5b260cdd, perfil Default)

Correr no PowerShell, a partir de `ferramentas\robo-facebook` do repo:

```bash
powershell -ExecutionPolicy Bypass -File .\instalar-robo-facebook.ps1 -Ensaio
```

```bash
powershell -ExecutionPolicy Bypass -File .\instalar-robo-facebook.ps1
```

O instalador copia os ficheiros para `C:\BoraLocal\Desktop-PC-antigo\ferramentas\robo-facebook`, regista a tarefa
`CerebroFacebookBora` e arranca o servidor na porta 8793. Depois, **uma vez só**: em `chrome://extensions`, carregar
sem compactação a pasta `vigia-facebook-bora` dessa árvore. A extensão abre sozinha o separador fixo do Business Suite
numa janela própria. **Nunca** abre o WhatsApp Web e não mexe no robô do WhatsApp: outra pasta, outra porta, outra
tarefa, outra extensão.

Na 1.ª ronda, o que já está na caixa de entrada fica como `base`: não se responde a histórico. Se a leitura do ecrã
falhar, a extensão grava `diagnostico-ecra.json` ao lado do servidor e escreve `pc-leitura-falhou` no `e2e_log`. Os
seletores afinam-se com esse retrato.

## Desligar

No painel: **Conversas ao vivo → Facebook e Instagram → Robô ligado** (ou só um canal). Também se pode mudar
`voz_redes_robo_ligado` para `false`. As duas portas veem a mudança na ronda seguinte.

## Testes

```bash
python3 -m pytest -q ferramentas/robo-facebook/tests
```

```bash
node --test ferramentas/robo-facebook/tests/*.test.js
```
