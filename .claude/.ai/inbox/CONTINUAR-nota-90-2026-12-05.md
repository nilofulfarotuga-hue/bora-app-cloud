# CONTINUAR — missão nota-90-2026-12-05

> Rede de segurança: se a sessão da nuvem acabar a meio, a sessão seguinte começa por aqui.
> Atualizado a 05/12/2026 ~14:35 UTC. O registo passo a passo está no `e2e_log`
> (`fluxo = 'nota-90-2026-12-05'`); as regras da missão em `PROMPT_nota90_2026-12-05.md`
> e em `.claude/.ai/provas/nota-90-2026-12-05/ESPEC.md`.

## Regras que apareceram a meio (valem até ao fim)

- Adendo 4 (Danilo, 05/12 ~11:00): reler o que se fez com olhos de revisor; cada problema é
  um `achado-N` no e2e_log (reportado → corrigido, commit `fix(achado-N)`); criar agentes,
  skills e robôs é permitido (robôs: Haiku, porteiro `ia_claude_pode`, ração diária,
  `ia_gastos`, interruptor); ler as notas `revisao-claude-ai` antes de cada bloco; enviar o
  ramo a cada bloco fechado.
- Trava (revisão da Claude.ai, e2e 23256): migração recusada pela trava = `PROPOSTA_*.sql` +
  `COMO-APLICAR.md` e segue-se. Não se reescreve, não se parte, não se tiram palavras para
  passar. Os ficheiros da trava só o Danilo muda.
- Apple Pay (B1) fica com a Claude.ai; quando o ramo tiver o que ela precisa, linha
  `b1-apple-pay-ramo-pronto` no e2e_log.
- achado-10 (preço de balcão legível por qualquer pessoa) é bloco próprio no FIM da fase 2,
  sem mudar preços, com o `revisor-dinheiro`: primeiro listar todas as leituras de
  `products`, passar cliente e visitante para colunas explícitas sem as duas colunas, só
  depois fechar as duas colunas e dar ao parceiro e ao admin função própria. Se a prova
  mostrar que parte algo, parar e reportar. Inventário começado: a projeção partilhada em
  `lib/stores/restaurant_store.dart` (~linha 544) pede as duas colunas e serve cliente e
  parceiro ao mesmo tempo; `shelfPricePerKg` entra nas contas de produtos ao peso.

## Onde está cada coisa

- Produção: ramo `autonomous-night-2026-04-29`. Nunca enviar direto.
- Fase 1: ramo `ai/2026-12-05-nota-90-fase1`, pedido de revisão 102. Suíte local verde
  (4733 testes). Falta: CI do iPhone verde no último commit → marcar pronto →
  `node .claude/tools/publicar/publicar-pedido.mjs 102 --esperar-ci` → `relancar_ios.py` →
  conferir Android, web (skill `prova-web-nuvem`) e iPhone → linhas no e2e_log.
  Depois de publicar: ler no registo da compilação Android o passo "Relatório — bibliotecas
  nativas e páginas de 16 KB" (achado-47) e subir os plugins que aparecerem.
- Fase 2: ramo `ai/2026-12-05-nota-90-fase2`, pedido de revisão 104. Já tem B6, B7, B8, B12.
  Em ramos locais de ajudantes (não enviados; se o contentor morrer, perdem-se e refazem-se
  com os guiões de workflow, cujo texto está no e2e_log 23315 e nos relatórios):
  `ai/nota90-wt-b9-descobrir`, `-b10-inicio-vivo`, `-b11-ecra-bloqueado`,
  `-b13-pedido-grupo`, `-b14-presente`, `-b15-garantia`, `-a2-convite-link`.
  Juntar cada um ao ramo da fase 2 (conflitos por união em `interruptores_app.dart`,
  `admin_menu_registry.dart`, `admin_platform_settings_screen.dart`, `main.dart`; no
  `strings_en.dart` ficar com o nosso e regenerar com `tool/l10n/gerar_dicionario.py --write`),
  correr analyze, testes e o Juiz, enviar.
- Fase 0 (visual v2, modo escuro, letra grande, personalidade): ramos locais
  `ai/nota90-wt-b01-visual` → `-b01-acessibilidade` → `-b02-personalidade`, em cadeia, tudo
  atrás de interruptor. Juntar depois da fase 2, em pedido próprio.
- Fases 3 a 6 e Bloco F: por começar.

## Parado à espera do Danilo (só ele destrava a trava)

SQL pronto em `supabase/migrations/PROPOSTA_20261205_nota90_*.sql`, ordem e passos em
`.claude/.ai/missoes/nota-90-2026-12-05/COMO-APLICAR.md`: B7 (ordenar lojas), B6 (avaliações),
B12 (notificações à escolha), e as dos blocos novos quando chegarem. A app funciona sem elas:
cada funcionalidade nasce desligada.

## Precisa do PC ou de telemóvel

Fotos do Continente (B2, se a cópia deixar restos), 3 pagamentos MB WAY seguidos (B1),
capturas em Android/iPhone reais (B3, B4, B11), cópia do prompt para o Obsidian.

## Por fazer no fim

- (c) do adendo 4: reconstituir as migrações de produção sem ficheiro a partir de
  `supabase_migrations.schema_migrations` (só ficheiros novos, nada corre em produção; o repo
  é público: passar fiscal de segredos antes de gravar).
- Robô candidato "moderador das avaliações" (Haiku, porteiro, ração, interruptor) depois de o
  B6 estar aplicado.
- Bloco F: relatório, digest em `claude_ai_memoria`, página `paridade-nota-depois-nota-90`,
  e2e `fim`, Telegram em 6 linhas.
