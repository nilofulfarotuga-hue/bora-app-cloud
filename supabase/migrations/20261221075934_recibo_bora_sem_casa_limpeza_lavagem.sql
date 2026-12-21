-- Aplicada em producao a 21/12/2026 pela Claude.ai (por MCP). Texto igual ao servidor
-- (supabase_migrations.schema_migrations versao 20261221075934).
-- 21/12/2026, autorizado pelo Danilo (08:59, resposta "Sim" ao pedido que nomeava esta mudança): Casa, Limpeza e Lavagem =
-- intermediário desde 20/12/2026. Deixam de pedir recibo verde à Bora. Antes de 20/12 e as Entregas ficam iguais.
do $mig$
declare
  v_def text := pg_get_functiondef('public._recibo_resumo_calc(integer,integer,uuid)'::regprocedure);
  v_novo text;
begin
  if position('v_intermediario_desde' in v_def) > 0 then return; end if;
  v_novo := replace(v_def,
    'AND b.scheduled_at >= v_ini AND b.scheduled_at < v_fim',
    'AND b.scheduled_at >= v_ini AND b.scheduled_at < v_fim AND b.scheduled_at < v_intermediario_desde');
  v_novo := replace(v_novo,
    'AND coalesce(b.completed_at, b.done_at, b.created_at) < v_fim',
    'AND coalesce(b.completed_at, b.done_at, b.created_at) < v_fim AND coalesce(b.completed_at, b.done_at, b.created_at) < v_intermediario_desde');
  v_novo := replace(v_novo,
    'AND p.confirmed_at >= v_ini AND p.confirmed_at < v_fim',
    'AND p.confirmed_at >= v_ini AND p.confirmed_at < v_fim AND p.scheduled_at < v_intermediario_desde');
  v_novo := replace(v_novo,
    '  v_conta_trava boolean;',
    '  v_intermediario_desde CONSTANT timestamptz := timestamp ''2026-12-20 00:00'' AT TIME ZONE ''Europe/Lisbon'';' || chr(10) || '  v_conta_trava boolean;');
  if (length(v_novo) - length(replace(v_novo, 'v_intermediario_desde', ''))) / length('v_intermediario_desde') <> 4 then
    raise exception 'texto inesperado em _recibo_resumo_calc: nada mudado';
  end if;
  execute v_novo;
end
$mig$;
