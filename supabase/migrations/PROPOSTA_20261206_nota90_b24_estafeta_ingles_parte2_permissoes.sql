-- nota-90 B24 (06/12/2026) — PARTE 2 (RECOMENDADA, logo a seguir à parte 1).
-- Fecha a anon as DUAS funções criadas na parte 1 (regra CLAUDE.md §5: função
-- nova nasce fechada a anon). Não tira nada a ninguém: são funções novas, e
-- dentro delas quem não tem sessão já recebe 'auth_required'/'admin_only'.
-- Sem esta parte as duas funções ficam executáveis por anon/PUBLIC (privilégio
-- por defeito), contra a regra. Os REVOKE são só sobre as funções acabadas de
-- criar na parte 1: aplicar sempre que se aplicar a parte 1.
revoke execute on function public.driver_set_lang(text) from public, anon;
revoke execute on function public.admin_set_driver_lang(uuid, text) from public, anon;
grant execute on function public.driver_set_lang(text) to authenticated;
grant execute on function public.admin_set_driver_lang(uuid, text) to authenticated;
