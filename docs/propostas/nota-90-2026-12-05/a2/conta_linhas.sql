-- A2 · quantas linhas há nas tabelas em que o bloco em rollback mexe
-- (usado por correr_prova.sh antes e depois do bloco: têm de ser iguais).
select (select count(*) from public.bora_tokens) || '/' ||
       (select count(*) from public.referral_invites) || '/' ||
       (select count(*) from public.referral_antifraude);
