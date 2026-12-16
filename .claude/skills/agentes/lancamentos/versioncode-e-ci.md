# versionCode e CI

- O versionCode é do CI (GitHub Actions `build_android.yml`). Nunca se mexe à mão (CLAUDE.md global §7).
- Push no ramo de produção dispara o build Android e o deploy web: antes de juntar, ver que ficheiros viajam.
- iPhone: TestFlight e revisão da Apple (skill `apple-conta-e-loja` tem as lições da conta).
- CI vermelho: ler o passo que falhou e a mensagem; mandar ao engenheiro/Claude Code com o link. Não reenviar igual.
- `[skip ci]` só em commits que não mudam a app (ex.: vigias e documentos).
