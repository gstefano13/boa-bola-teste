-- Kanban da área do dev. Rodar primeiro no banco de TESTE (obhrxutnpgknvuqqlfvb).
-- Só quem está na tabela devs lê ou escreve.

create or replace function public.kanban_sou_dev()
returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.devs where jogador_id = auth.uid()) $$;

create table if not exists public.kanban_cartoes (
  id uuid primary key default gen_random_uuid(),
  titulo text not null check (length(trim(titulo)) between 1 and 140),
  descricao text,
  coluna text not null default 'ideias' check (coluna in ('ideias','fazer','fazendo','teste','pronto')),
  area text,
  prioridade text not null default 'media' check (prioridade in ('alta','media','baixa')),
  responsavel uuid references public.jogadores(id) on delete set null,
  posicao double precision not null default 0,
  criado_por uuid default auth.uid() references public.jogadores(id) on delete set null,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now()
);
create index if not exists kanban_cartoes_coluna_idx on public.kanban_cartoes (coluna, posicao);

create or replace function public.kanban_tocar() returns trigger language plpgsql set search_path = public as $$
begin new.atualizado_em := now(); return new; end $$;
drop trigger if exists kanban_cartoes_tocar on public.kanban_cartoes;
create trigger kanban_cartoes_tocar before update on public.kanban_cartoes
  for each row execute function public.kanban_tocar();

alter table public.kanban_cartoes enable row level security;
drop policy if exists "kanban só dev" on public.kanban_cartoes;
create policy "kanban só dev" on public.kanban_cartoes for all to authenticated
  using (public.kanban_sou_dev()) with check (public.kanban_sou_dev());
revoke all on public.kanban_cartoes from anon;

-- lista de devs (pra escolher responsável). Quem não é dev recebe lista vazia.
create or replace function public.kanban_devs()
returns table (id uuid, nome text)
language sql stable security definer set search_path = public
as $$
  select d.jogador_id, coalesce(nullif(j.apelido, ''), j.nome, 'Dev')
  from public.devs d left join public.jogadores j on j.id = d.jogador_id
  where public.kanban_sou_dev()
  order by 2
$$;
revoke execute on function public.kanban_devs() from public, anon;
revoke execute on function public.kanban_sou_dev() from public, anon;
grant execute on function public.kanban_devs() to authenticated;
grant execute on function public.kanban_sou_dev() to authenticated;
