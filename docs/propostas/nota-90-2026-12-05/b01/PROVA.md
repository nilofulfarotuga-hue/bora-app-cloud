# Prova — B0.1 parte A (sistema visual v2 e modo escuro)

Missão `nota-90-2026-12-05` · ramo `ai/nota90-wt-b01-visual` · base `fadabcd`.
Nada foi aplicado no servidor nem publicado.

## 1. Com os interruptores desligados a app é a de hoje

**Como se provou.** O código de base (`fadabcd`) foi copiado para uma pasta à parte e
os 10 ecrãs principais foram montados na MESMA fábrica de fotos
(`test/golden/nota90_b01_fabrica.dart`) com o tema de hoje. Depois montaram-se os
mesmos 10 ecrãs com o código deste bloco e o conjunto `v1` (os dois interruptores
desligados). Resultado em `comparacao_antes_v1.txt`:

- 9 de 10 fotos **iguais byte a byte**.
- A 10.ª (acompanhar pedido) difere só numa caixa de cerca de 40×13 píxeis: a
  hora de "Chega em ~25 min · às HH:MM", que usa o relógio do momento.

**Fotos velhas.** Nenhuma foto antiga de `test/golden/_fotos` entra no commit. Os
testes antigos foram corridos com o código deste bloco e comparados com o que o
código de base gera nesta máquina (`fotos_velhas.txt`): 136 de 147 iguais byte a
byte; as outras 11 mudam sozinhas de corrida para corrida (3 mostram a hora do
momento, 8 são do ecrã animado do Amigo) — verificado com o código de base.

**Teste que guarda isto:** `test/nota90_b01_visual_v2_test.dart`, grupo "o conjunto v1 é a app de hoje, valor a valor"
(cada cor, canto e sombra do `v1` é a constante de sempre; o `ThemeData` do `v1` é o
`AppTheme.lightTheme`; as constantes de `AppColors`/`AppSpacing` não mudaram).

## 2. Fotos novas dos 10 ecrãs

`test/golden/nota90_b01_dez_ecras_test.dart` monta os ecrãs reais (com o SDK do
Supabase a falar com um servidor de brincar) e tira 30 fotos:
`test/golden/_fotos/nota90_b01_<ecrã>_{v1,v2_claro,v2_escuro}.png`.

Lado a lado (antes · v2 claro · v2 escuro) em
`.claude/.ai/provas/nota-90-2026-12-05/b01/<ecrã>_antes_v2claro_v2escuro.png`.

O que as fotos NÃO mostram (limite da fábrica, não da app): o mapa (não há Google
Maps em teste, fica vazio), os emojis (não há fonte de emoji, saem como quadrados)
e as fotos reais das lojas (o servidor de brincar não as serve).

## 3. Contraste

`test/nota90_b01_visual_v2_test.dart`, grupo "contraste WCAG AA": percorre todos os
pares texto/fundo de `BoraTema.paresDeTexto` no v2 claro e no v2 escuro e falha se
algum ficar abaixo do mínimo (4,5:1; 3:1 nos dois pares de ícone/texto grande).
Números na tabela do `DIRECAO-VISUAL.md`.

O teste mede os pares DECLARADOS no tema. Não mede píxeis dos ecrãs: uma cor que
ainda esteja escrita à mão num ecrã (ver "O que falta") não passa por ele.

## 4. Regra do laranja

- Skill `audit-orange-rule` nos 10 ecrãs: saída em `auditoria_laranja.txt`. Nove
  com 0 ou 1; o carrinho aparece com 2 porque o MESMO botão "Finalizar pedido"
  está em dois ramos de um if/else (loja "em breve" = desligado; senão = ligado) —
  no ecrã só existe um. Na base o carrinho tinha mais dois laranjas (um
  subtítulo e uma linha do resumo), que passaram a `nota`.
- A skill só conhece `AppColors.accent`/`BoraAccentButton`; não vê
  `context.tema.destaque`. Por isso o teste deste bloco conta os dois
  (grupo "os 10 ecrãs principais leem do tema"): no máximo um por ecrã, com a
  exceção acima explicada.
- No v2 o botão redondo de ajuda ("?") deixa de ser laranja (passa a verde): era o
  segundo laranja em quase todos os ecrãs. No v1 fica laranja, como hoje. **As
  fotos v2 desta pasta já o mostram verde.**

## 5. Servidor (proposta, NÃO aplicada)

`supabase/migrations/PROPOSTA_20261205_nota90_b01_visual_v2.sql`: duas linhas em
`platform_settings` (`feature_visual_v2`, `feature_modo_escuro`), as duas `false`,
com `on conflict (key) do nothing`. Prova em base local descartável:
`00_base_local.sql` + `prova_b01.sql` + `correr_prova.sh` → `saida_prova.txt`
("PROVA B0.1: 7 afirmacoes certas"). Sem a migração a app lê "desligado" por
omissão: nada muda.

## 5b. Letra grande e rótulos de acessibilidade (06/12/2026)

- **Terceiro interruptor `feature_letra_grande`** (desligado na app, no painel
  PT-BR e na PROPOSTA; a prova local conta agora 3 chaves e 4 linhas e passa:
  `saida_prova.txt`). Ligado, aparece Perfil → Tamanho da letra: Normal (1,0),
  Grande (1,15), Muito grande (1,3). O fator MULTIPLICA o `textScaler` do
  telemóvel (quem já tem letra grande no sistema não perde nada). Independente
  do visual v2. Guardado no aparelho.
- **Desligado é a app de sempre:** `Aparencia.aplicarLetra` devolve a árvore
  tal e qual (o mesmo objeto, nem cria `MediaQuery`) — teste "desligado: a
  árvore passa tal e qual".
- **Rótulos para TalkBack/VoiceOver:** todos os botões só de ícone dos 10 ecrãs
  passaram a ter `tooltip` (favorito e carrinho na loja, limpar pesquisa, +/−/
  apagar no carrinho, +/− sacolas no estafeta). O teste "nos 10 ecrãs, todo o
  botão só de ícone tem rótulo" falha se aparecer um novo sem rótulo. Os botões
  com texto já eram lidos pelo próprio texto.
- **Laranja (skill `audit-orange-rule`, 06/12):** os 10 ecrãs com 0 ou 1; o
  carrinho continua a contar 2 pelo if/else explicado acima (o botão é um só no
  ecrã; já era assim na produção).

- **Bateria de 06/12 (depois de juntar a produção):** 443 ficheiros de teste
  (todos os que citam um ficheiro mexido + `test/l10n_*`) → 5346 testes, todos
  verdes. As fotos antigas que a corrida reescreve diferem das guardadas no
  repo por causa da máquina, não deste bloco: amostra de 3 testes de fotos
  (`telas_principais`, `limpeza_planos_passos`, `grelha_categorias`) corrida
  com o código da produção nesta máquina → fotos iguais byte a byte às deste
  ramo. Nenhuma foto antiga entra no commit.

## 5c. Notas do revisor de fase (06/12/2026)

1. **Sem rede não se apaga nada.** `Aparencia.atualizarInterruptores` lia o
   recurso `false` de `InterruptoresApp` como se fosse resposta do servidor:
   sem rede gravava `false` no aparelho e a app saltava do v2 para o v1 a
   meio. Agora usa `InterruptoresApp.lidoDoServidor` (devolve `null` quando
   não deu para ler ou a chave não veio) e só aplica/grava o que o servidor
   de facto respondeu; o resto fica como está guardado. Testes: "sem rede:
   NÃO apaga o que está guardado nem salta de visual" e "resposta real
   \"false\" do servidor desliga e grava; chave que não veio fica como estava".
2. **O toque nas categorias não se perde durante a aragem.** `RespirarMosaico`
   trocava entre `filho` e `Transform(child: filho)`; o dedo recolhe a aragem
   no mesmo instante, o mosaico remontava e o toque perdia-se. Agora o mosaico
   está SEMPRE dentro do mesmo `Transform` (matriz identidade quando parado).
   Teste: "tocar num mosaico a meio da aragem abre-o (o mosaico não remonta)"
   — carrega, passam fotogramas, levanta: com o código antigo dava 0 toques,
   agora 1, e o elemento do mosaico é o mesmo antes e depois.
3. **Modo escuro nasce em CLARO, não Automático.** Quando se ligar
   `feature_modo_escuro`, quem não escolheu nada fica em Claro
   (`Aparencia.escolhaPorOmissao`). Motivo: os outros ecrãs da app (fora dos
   10) ainda não leem o tema; com Automático, quem tem o telemóvel em escuro
   ficava com metade da app escura e metade clara sem ter escolhido. Quem
   quiser escolhe Automático ou Escuro em Perfil → Aparência. Voltar a pôr
   Automático por omissão só depois do ponto 5 da secção seguinte. Teste:
   "ligar o feature_modo_escuro não põe ninguém no escuro sem escolher".

## 6. O que falta (fica para a Fase 6, antes de ligar)

1. **Só o primeiro ecrã de cada um dos 10 foi revisto a olho.** A troca de cores foi
   feita por script em todo o ficheiro (cada cor de hoje → campo do tema com o mesmo
   valor no v1), mas folhas, diálogos e estados raros desses ecrãs não foram
   fotografados no v2.
2. **Cores que ficaram escritas à mão nos 10 ecrãs:** `Colors.white` em texto/ícone
   sobre verde ou sobre foto; cores de SnackBar; os tons `Colors.orange.shadeNNN` de
   avisos (10 linhas no início do estafeta, 2 no acompanhar pedido, 2 no painel do
   parceiro); alguns cinzentos sem campo no tema; 2 linhas onde o tema não está à mão.
3. **Cabeçalhos em degradê** (início do cliente, loja) continuam com o verde vivo de
   hoje: no escuro destoam da barra de cima.
4. **Peças partilhadas fora dos 10 ficheiros** ainda com cores de hoje (vistas nas
   fotos do escuro): o cartão "Sou o Amigo" da página inicial fica branco, a faixa
   "Falta: selfie…" do estafeta fica rosa-claro, o seletor PT/EN e o sino. Foram
   passadas ao tema, por aparecerem no primeiro ecrã: botão de ajuda, aviso de
   alergénios, campo da nota, aviso legal do pagamento, aviso do cartão guardado e
   o botão "Ordenar".
5. **Os outros ecrãs da app** (tudo o que não é um dos 10) não leem o tema: com o v2
   ligado ficam com as cores de hoje sobre a barra de cima nova.
6. **Fotos v2 com dados reais** (fotos de lojas, mapa, emojis) só num telemóvel.
7. **Ligar:** primeiro `feature_visual_v2`; o `feature_modo_escuro` só depois de os
   pontos 2 a 5 estarem fechados.
