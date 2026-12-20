-- Missão equipa-reforco-2026-12-17, bloco 6 (17/12/2026 14:30, depois da janela sem mudanças em produção).
-- Vídeos das tarefas de navegador dos agentes do Hermes: o emerson.py (VPS) envia /opt/data/videos/<tarefa>-*.webm
-- para este balde PRIVADO ao fechar a tarefa e põe "video: storage:hermes-videos/<ficheiro>" na prova do despacho.
-- Só o painel admin lê (URL assinada). Apagam-se ao fim de 7 dias na VPS; no balde ficam como prova.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('hermes-videos', 'hermes-videos', false, 52428800, array['video/webm'])
on conflict (id) do nothing;

drop policy if exists "admin ve hermes-videos" on storage.objects;
create policy "admin ve hermes-videos" on storage.objects
  for select to authenticated
  using (bucket_id = 'hermes-videos' and public.is_admin());
