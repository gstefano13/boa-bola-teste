-- Cadastros na área do dev (analytics.html). Rodar primeiro no banco de TESTE.
-- Tudo passa por funções que conferem e_dev(): quem não é dev não lê nem muda nada.

-- lista de contas com tudo que o dev usa: contato, uso, peladas e funções
create or replace function public.cadastros_dev()
returns table (
  id uuid, nome text, apelido text, email text, criado_em timestamptz,
  confirmado boolean, ultimo_login timestamptz, ultimo_acesso timestamptz,
  acessos_30d bigint, dias_ativos_30d bigint, dispositivo text, cidade text, estado text,
  dev boolean, peladas jsonb
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not e_dev() then raise exception 'Sem permissão'; end if;
  return query
    select j.id, j.nome, j.apelido, u.email::text, j.criado_em,
      u.email_confirmed_at is not null, u.last_sign_in_at,
      a.ultimo, coalesce(a.n30, 0), coalesce(a.dias30, 0), a.dispositivo, a.cidade, a.estado,
      exists (select 1 from devs d where d.jogador_id = j.id),
      coalesce((select jsonb_agg(jsonb_build_object('pelada_id', m.pelada_id, 'nome', p.nome, 'papel', m.papel, 'tipo', m.tipo) order by p.nome)
                from membros m join peladas p on p.id = m.pelada_id where m.jogador_id = j.id), '[]'::jsonb)
    from jogadores j
    join auth.users u on u.id = j.id
    left join lateral (
      select max(x.criado_em) ultimo,
             count(*) filter (where x.criado_em > now() - interval '30 days') n30,
             count(distinct (x.criado_em at time zone 'America/Sao_Paulo')::date) filter (where x.criado_em > now() - interval '30 days') dias30,
             (array_agg(x.dispositivo order by x.criado_em desc))[1] dispositivo,
             (array_agg(x.cidade order by x.criado_em desc) filter (where x.cidade is not null))[1] cidade,
             (array_agg(x.estado order by x.criado_em desc) filter (where x.cidade is not null))[1] estado
      from acessos x where x.jogador_id = j.id
    ) a on true
    order by j.criado_em desc;
end $$;

-- liga ou desliga o dev de uma conta. Não deixa tirar o próprio dev nem ficar sem nenhum dev.
create or replace function public.dev_definir(jogador uuid, ligar boolean)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not e_dev() then raise exception 'Sem permissão'; end if;
  if not exists (select 1 from auth.users where id = jogador) then raise exception 'Só conta com login pode ser dev'; end if;
  if ligar then
    insert into devs (jogador_id) values (jogador) on conflict do nothing;
  else
    if jogador = auth.uid() then raise exception 'Você não pode tirar o seu próprio acesso de dev'; end if;
    delete from devs where jogador_id = jogador;
    if not exists (select 1 from devs) then raise exception 'O Anotou precisa ter pelo menos um dev'; end if;
  end if;
end $$;

-- muda a função de alguém numa pelada: papel (presidente/jogador) e tipo (mensalista/avulso)
create or replace function public.dev_definir_membro(pelada uuid, jogador uuid, papel_ text, tipo_ text)
returns void language plpgsql security definer set search_path = public
as $$
begin
  if not e_dev() then raise exception 'Sem permissão'; end if;
  if papel_ not in ('presidente', 'jogador') then raise exception 'Papel inválido'; end if;
  if tipo_ not in ('mensalista', 'avulso') then raise exception 'Tipo inválido'; end if;
  if papel_ = 'jogador' and not exists (
    select 1 from membros where pelada_id = pelada and papel = 'presidente' and jogador_id <> jogador
  ) and exists (select 1 from membros where pelada_id = pelada and jogador_id = jogador and papel = 'presidente') then
    raise exception 'A pelada ficaria sem presidente. Torne outra pessoa presidente antes.';
  end if;
  update membros set papel = papel_, tipo = tipo_ where pelada_id = pelada and jogador_id = jogador;
  if not found then raise exception 'Essa pessoa não está nessa pelada'; end if;
end $$;

revoke execute on function public.cadastros_dev() from public, anon;
revoke execute on function public.dev_definir(uuid, boolean) from public, anon;
revoke execute on function public.dev_definir_membro(uuid, uuid, text, text) from public, anon;
grant execute on function public.cadastros_dev() to authenticated;
grant execute on function public.dev_definir(uuid, boolean) to authenticated;
grant execute on function public.dev_definir_membro(uuid, uuid, text, text) to authenticated;
