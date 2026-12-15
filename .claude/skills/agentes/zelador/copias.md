# Cópias de segurança

- Antes de qualquer mudança num ficheiro de configuração ou rotina: cópia `<ficheiro>.bak-<motivo>-AAAAMMDD` ao lado
  (é o padrão usado na VPS; ex. `emerson.py.bak-organograma-20261215`).
- Dados de produção (Supabase): correção só com tabela de cópia `bkp_<nome>_AAAAMMDD` com RLS ligada, e nunca nas
  janelas 11:30-14:30 e 18:30-22:30 (erros-aprendidos 13/12: o servidor travou e ~240 pedidos falharam).
- Pasta `/opt/data/backups` existe; o que lá vai e com que frequência: POR CONFIRMAR (Claude.ai).
- Uma cópia só conta se se conseguir ler de volta (abrir, contar linhas, comparar tamanho).
