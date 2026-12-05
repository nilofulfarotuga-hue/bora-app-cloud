# lojas/ — o que as lojas de apps mostram (Google Play e App Store)

> Criado a 05/12/2026 (missão `nota-90-2026-12-05`, bloco B4). Antes disto as notas de versão
> viviam em `ios/notas_de_versao.json`, só iam para a App Store e repetiam-se desde a 1.0.34.

## Notas de versão ("O que há de novo")

Um ficheiro de texto por idioma, com o nome `whatsnew-<idioma>`. O mesmo ficheiro serve as duas lojas.

| Pasta | Quem lê | Idiomas hoje |
|---|---|---|
| `lojas/notas_de_versao/` | Play (`build_android.yml`, entrada `whatsNewDirectory`) **e** App Store (`.github/scripts/ios_publicar.py`) | `whatsnew-pt-PT` |
| `lojas/notas_de_versao_app_store/` | só a App Store | `whatsnew-en-US` (usado quando a ficha da Apple tiver inglês ou outro idioma sem ficheiro próprio) |

Regras:

1. **Quem publica uma fase ou uma missão atualiza `lojas/notas_de_versao/whatsnew-pt-PT` no mesmo
   pedido de revisão**, com o que mudou de facto para quem usa a app. Português de Portugal,
   tratamento por "tu", sem nomes de cadeias onde a Bora só compra.
2. **Máximo 500 caracteres por ficheiro** (limite da Play; a App Store aceita 4000). O teste
   `test/nota90_b4_fichas_das_lojas_test.dart` falha se passar.
3. Na pasta `lojas/notas_de_versao/` só entram ficheiros `whatsnew-<idioma>` de idiomas que a
   ficha da **Play** tem (hoje `pt-PT`). Um idioma que só exista na App Store vai para a outra pasta.
4. `{versao}` é trocado pelo número da versão **só na App Store**; a Play publica o texto tal como
   está, por isso `{versao}` só pode aparecer nos ficheiros de `lojas/notas_de_versao_app_store/`.
5. Se ninguém atualizar o ficheiro, o `ios_publicar.py` repara que a nota já saiu numa das 5
   versões anteriores, escreve uma nota neutra ("Correções e pequenas melhorias…") em vez de voltar
   a anunciar como novo o que já é velho, e deixa um aviso amarelo na corrida do iPhone. A Play não
   tem essa rede: repete o ficheiro tal como está.
6. Na App Store nenhum idioma da ficha fica sem nota (a Apple recusa a submissão com o campo
   vazio): um idioma sem ficheiro leva a nota em inglês (`whatsnew-en-US`) e a corrida avisa.
   Para ter texto próprio, cria-se `lojas/notas_de_versao_app_store/whatsnew-<idioma>`.

## Nome, descrição e idioma da ficha

- Nome combinado para as duas lojas: **Bora — entregas e serviços** (26 caracteres; o limite é 30
  nas duas). Textos da App Store em `ios/APP_STORE_COPY.md`.
- O nome, a descrição e as capturas **não** vão pelo CI: mudam-se no App Store Connect e na Play
  Console. O `ios_publicar.py` só **lê** a ficha da Apple em cada envio (idioma principal, idiomas e
  nome) e avisa se não for pt-PT com o nome combinado.
- O "Idiomas" que a página da App Store mostra vem do **binário**, não da ficha:
  `ios/Runner/pt-PT.lproj/` (registado no `project.pbxproj`) e `CFBundleLocalizations` no `Info.plist`.
