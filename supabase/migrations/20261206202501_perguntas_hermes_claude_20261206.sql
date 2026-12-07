-- Autorizado pelo Danilo na entrevista de voz de 06/12/2026 (pergunta 30: "Sim. Pode fazer tudo isso").
-- Aplica o SQL guardado na pagina sql-perguntas-hermes-2026-12-06 (so CREATE, INSERT e GRANT).
do $m$
declare s text;
begin
  select substring(conteudo from position('create table if not exists public.hermes_perguntas' in conteudo))
    into s from public.claude_ai_memoria where pagina = 'sql-perguntas-hermes-2026-12-06';
  if s is null or length(s) < 1000 then raise exception 'SQL nao encontrado'; end if;
  execute s;
end $m$;
