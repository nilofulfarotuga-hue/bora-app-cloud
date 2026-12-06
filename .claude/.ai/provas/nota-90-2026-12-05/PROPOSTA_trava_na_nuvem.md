# PROPOSTA — pôr a Trava a verificar nas sessões da nuvem (achado-1 e achado-2)

> Missão nota-90-2026-12-05, Adendo 4 (b). Escrito a 05/12/2026 pelo Claude Code na nuvem.
> Os dois ficheiros abaixo são da própria Trava (`permissions.deny` proíbe o agente de os editar).
> Por isso fica aqui o conserto pronto, para o Danilo ou a Claude.ai aplicarem no PC.

## O que se passa

Na nuvem, os 5 ganchos de `.claude/settings.json` falhavam em todas as chamadas com `exit 127`
(230 falhas até às 11:14 desta sessão, tipo `hook_non_blocking_error`). O Claude Code trata o 127
como erro que não bloqueia, por isso a Trava ficava calada: nem verificava nem travava.

Causa: os comandos têm o caminho do PC escrito por inteiro.

```
bash /c/Users/danil/Desktop/projetosflutter/bora_app/.claude/hooks/protege-dinheiro.sh
bash /c/Users/danil/Desktop/projetosflutter/bora_app/.claude/hooks/protege-banco.sh
bash C:/Users/danil/Desktop/projetosflutter/bora_app/.claude/hooks/git-guardrails.sh
bash /c/Users/danil/Desktop/projetosflutter/bora_app/.claude/.ai/knowledge/_tools/injeta-digest.sh
bash /c/Users/danil/Desktop/projetosflutter/bora_app/.claude/.ai/knowledge/_tools/aprender-detector.sh
```

Na nuvem o repo está em `/home/user/bora-app-cloud`; esse caminho não existe.

Os scripts em si funcionam em Linux. Testados à mão no contentor (05/12, 11:12):
editar `pricing_service.dart` → bloqueia (2); editar um ecrã normal → passa (0); `select 1` → passa;
`create or replace function quote_order_pricing` → bloqueia; `truncate table orders` → bloqueia;
`git push` normal → passa; `git push --force` → bloqueia; o digest e o detetor de correções
respondem com o JSON certo.

## O que já ficou feito nesta sessão (sem tocar na Trava)

No contentor criei o caminho que os ganchos procuram, a apontar para o repo:

```bash
mkdir -p /c/Users/danil/Desktop/projetosflutter
ln -sfn /home/user/bora-app-cloud /c/Users/danil/Desktop/projetosflutter/bora_app
```

Prova: a partir das 11:13:48 o gancho `protege-banco.sh` deixou de falhar (antes eram 2 falhas por
cada comando, passou a 1). O `protege-dinheiro.sh`, o digest e o detetor usam o mesmo caminho e
passam a correr também. Isto vale só para este contentor; para as próximas sessões da nuvem pedi um
ambiente próprio com este passo no script de arranque (cartão de permissão do Danilo).

## O que falta, e só se resolve nos ficheiros da Trava

### 1. `.claude/settings.json` — caminho que funciona no PC e na nuvem

Trocar cada comando por um que tenta primeiro o caminho do PC (igual a hoje) e, se não existir, usa a
pasta do projeto que o Claude Code dá ao gancho:

```json
"command": "bash -c 'f=/c/Users/danil/Desktop/projetosflutter/bora_app/.claude/hooks/protege-banco.sh; [ -f \"$f\" ] || f=\"$CLAUDE_PROJECT_DIR/.claude/hooks/protege-banco.sh\"; exec bash \"$f\"'"
```

O mesmo para `protege-dinheiro.sh`, `git-guardrails.sh`, `injeta-digest.sh` e `aprender-detector.sh`
(estes dois em `.claude/.ai/knowledge/_tools/`). No PC nada muda: o ficheiro existe e corre o de sempre.

O terceiro (`git-guardrails.sh`) é o único escrito como `C:/Users/...`. Em Linux isso é um caminho
relativo à pasta onde se está, por isso o atalho acima não o apanha: continua a falhar na nuvem até
esta linha mudar.

### 2. `.claude/hooks/git-guardrails.py` — a regra dos ramos está velha (achado-2)

```python
RAMOS_PERMITIDOS = ["autonomous-night-2026-04-29"]
```

Como está no repo, o gancho recusa `git push origin ai/2026-12-05-x` ("so e permitido:
autonomous-night-2026-04-29") e deixa passar o push direto ao ramo de produção. A regra da casa desde
05/11 e 24/11 é a contrária: trabalha-se em `ai/...`, publica-se pelo `publicar-pedido.mjs`, nunca
push direto ao ramo principal. Não sei que versão corre no PC (os pedidos 99 a 101 saíram de ramos
`ai/`, por isso lá ou o ficheiro é outro ou quem manda é a tranca do `bora-mods`).

Conserto proposto:

```python
RAMO_PRODUCAO = "autonomous-night-2026-04-29"
PREFIXOS_PERMITIDOS = ("ai/",)

    for ramo in ramos_do_push(comando):
        if ramo == RAMO_PRODUCAO:
            bloqueia("push direto ao ramo de producao; publica-se com publicar-pedido.mjs", cru)
        if not ramo.startswith(PREFIXOS_PERMITIDOS):
            bloqueia("push para '%s'; so e permitido um ramo ai/..." % ramo, cru)
```

Enquanto esta regra não mudar, NÃO convém ligar o `git-guardrails` na nuvem: travava o envio dos
ramos `ai/` e a missão parava. As outras duas camadas continuam a proteger o git na nuvem:
`permissions.deny` (push forçado, `reset --hard`) e o `protege-banco.sh` (push forçado).

### 3. Testes da própria Trava com caminho antigo

`.claude/hooks/_push_forcado_testes.py` tem `HOOK = "/c/BoraLocal/projetosflutter/bora_app/..."`
(pasta antiga) e dá "10 casos, 10 falhas" em qualquer máquina onde essa pasta não exista. Trocar por
`os.path.join(os.path.dirname(os.path.abspath(__file__)), "protege-banco.sh")`.

## Como aplicar

No PC, o Danilo (ou a Claude.ai pelo Controlo Remoto, com ele a aprovar) edita os 3 ficheiros à mão,
corre `python .claude/hooks/_push_forcado_testes.py` e os testes do `bora-mods`, e faz commit só
desses ficheiros. Depois, numa sessão da nuvem nova, um comando qualquer deixa de mostrar o erro do
gancho.
