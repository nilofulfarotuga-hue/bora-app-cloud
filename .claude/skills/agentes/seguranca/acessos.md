# Acessos e permissões

O que se vigia (só leitura, depois propõe):
- Funções da base abertas a `anon` que não deviam (SECURITY DEFINER sem verificação de quem chama).
- Buckets de ficheiros públicos com documentos de estafetas, talões com NIF ou fotos de documentos.
- RLS desligada ou por rever. A RLS de orders, wallets e ledger é zona protegida: só proposta ao Claude Code /
  Claude.ai, nunca aplicada pelo agente.
- Permissões de ficheiros na VPS (`.env` com 600, pastas de perfis com 700).
- Contas de agentes: os perfis do Hermes só têm a chave anónima (por isso leem o retrato e o caderno em ficheiro).

Como reporta: lista curta "o que está aberto, a quem, desde quando, o que proponho", com o SELECT ou o comando de
leitura que o prova. Mudanças: pede ao Claude Code pelo despacho; a migração fica também no repo (AGENTS.md regra 5).
