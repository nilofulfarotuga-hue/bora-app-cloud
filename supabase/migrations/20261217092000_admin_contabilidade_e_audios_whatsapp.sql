-- Missão equipa-reforco-2026-12-17, bloco 7 — painel admin: ecrã Contabilidade e áudios do WhatsApp.
-- APLICADO pelo Claude Code a 17/12/2026 09:2x UTC pelo MCP. Nada de dinheiro: leitura de texto do livro e de ficheiros de áudio.

-- 1) O painel lê as páginas de contabilidade do livro (claude_ai_memoria tem RLS sem políticas; só o servidor lê). Só admins.
CREATE OR REPLACE FUNCTION public.admin_contabilidade_paginas()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN NOT public.is_admin() THEN jsonb_build_object('ok', false, 'error', 'forbidden')
         ELSE jsonb_build_object('ok', true, 'paginas', COALESCE((
           SELECT jsonb_agg(jsonb_build_object('pagina', m.pagina, 'titulo', m.titulo, 'conteudo', m.conteudo, 'atualizado_em', m.atualizado_em) ORDER BY m.pagina)
             FROM public.claude_ai_memoria m
            WHERE m.pagina LIKE 'contabilidade-%' OR m.pagina IN ('regras-fiscais-bora', 'ovos-fatura-aviario-2026-12')), '[]'::jsonb))
    END
$function$;
GRANT EXECUTE ON FUNCTION public.admin_contabilidade_paginas() TO authenticated, service_role;

-- 2) Bucket privado das notas de voz do WhatsApp (o servidor do PC envia com a chave de serviço) e a política para o
--    painel pedir links assinados (só admins).
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('whatsapp-audios', 'whatsapp-audios', false, 20971520, ARRAY['audio/ogg','audio/mpeg','audio/mp4','audio/webm','audio/wav'])
ON CONFLICT (id) DO NOTHING;
CREATE POLICY "admin ouve whatsapp-audios" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'whatsapp-audios' AND public.is_admin());

-- Prova: select (public.admin_contabilidade_paginas())->>'error';  -- 'forbidden' sem sessão de admin
--        select polname from pg_policy where polrelid = 'storage.objects'::regclass and polname = 'admin ouve whatsapp-audios';
