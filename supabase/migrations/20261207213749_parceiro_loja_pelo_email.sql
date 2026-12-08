-- Missão fecho-tudo-2026-12-07 · BLOCO C1 (fase 1). Loja antiga sem dono gravado
-- (restaurants.user_id e user_ vazios): a app encontrava-a comparando o email da conta com
-- restaurants.email, lido da lista pública. Na fase 2 o email da loja deixa de ser público,
-- por isso a pergunta passa a ser feita ao servidor: "há uma loja sem dono com o meu email?".
-- Hoje há 1 caso (uma loja aprovada, conta de parceiro com o mesmo email).
-- Não dá dono a ninguém nem muda permissões: só devolve o id.
create or replace function public.parceiro_loja_pelo_email()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select r.id
    from public.restaurants r
   where auth.uid() is not null
     and r.user_id is null
     and r.user_ is null
     and nullif(lower(btrim(r.email)), '') = lower(nullif(btrim(auth.email()), ''))
   order by r.submitted_at desc nulls last, r.id
   limit 1;
$$;
comment on function public.parceiro_loja_pelo_email() is
  'fecho-tudo-2026-12-07 C1: id da loja SEM dono gravado cujo email é o da conta com sessão (recurso do login do parceiro, sem expor restaurants.email).';
revoke execute on function public.parceiro_loja_pelo_email() from public, anon;
grant execute on function public.parceiro_loja_pelo_email() to authenticated, service_role;
