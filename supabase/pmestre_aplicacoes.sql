-- 08/12/2026: aplicações do Plano Mestre 2027 (página /plano-mestre/).
-- A página só grava por pmestre_salvar (anon não lê nem escreve a tabela direto).
create table if not exists public.pmestre_aplicacoes (
  id           uuid primary key default gen_random_uuid(),
  criado_em    timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  enviado      boolean not null default false,
  enviado_em   timestamptz,
  nome         text,
  email        text,
  whatsapp     text,
  aluno        text,
  investimento text,
  codigo       text,   -- código do link rastreado (/r/<codigo>) que trouxe a pessoa
  src          text,
  respostas    jsonb not null default '[]'::jsonb
);
alter table public.pmestre_aplicacoes enable row level security;
revoke all on public.pmestre_aplicacoes from anon, authenticated;
create index if not exists pmestre_aplicacoes_email on public.pmestre_aplicacoes (lower(email));

create or replace function public.pmestre_salvar(p_id uuid, p_respostas jsonb, p_enviar boolean, p_codigo text, p_src text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_id uuid := p_id;
  r jsonb := coalesce(p_respostas, '[]'::jsonb);
  f_nome text; f_email text; f_zap text; f_aluno text; f_inv text;
begin
  if jsonb_typeof(r) <> 'array' or jsonb_array_length(r) > 40 or length(r::text) > 60000 then
    return jsonb_build_object('ok', false, 'erro', 'respostas inválidas');
  end if;
  select x->>'r' into f_nome  from jsonb_array_elements(r) x where x->>'id' = 'nome';
  select x->>'r' into f_email from jsonb_array_elements(r) x where x->>'id' = 'email';
  select x->>'r' into f_zap   from jsonb_array_elements(r) x where x->>'id' = 'whatsapp';
  select x->>'r' into f_aluno from jsonb_array_elements(r) x where x->>'id' = 'aluno';
  select x->>'r' into f_inv   from jsonb_array_elements(r) x where x->>'id' = 'investimento';
  if coalesce(f_email, '') = '' then
    return jsonb_build_object('ok', false, 'erro', 'sem e-mail');
  end if;
  -- aluno do Método: cruzado pela base (e-mail ou WhatsApp), não perguntado
  if f_aluno is null then
    f_aluno := case when exists (
      select 1 from crm_alunos a
      where a.produto in ('MTBB', 'MTBB Vitalício')
        and (lower(a.email) = lower(f_email)
             or (length(regexp_replace(coalesce(f_zap, ''), '\D', '', 'g')) >= 10
                 and a.phone = regexp_replace(f_zap, '\D', '', 'g')))
    ) then 'Sim (pela base)' else 'Não (pela base)' end;
  end if;
  if v_id is not null and exists (select 1 from pmestre_aplicacoes where id = v_id) then
    update pmestre_aplicacoes set
      atualizado_em = now(), respostas = r,
      nome = left(f_nome, 200), email = lower(left(f_email, 200)), whatsapp = left(f_zap, 30),
      aluno = left(f_aluno, 60), investimento = left(f_inv, 80),
      codigo = coalesce(codigo, left(p_codigo, 40)), src = coalesce(src, left(p_src, 60)),
      enviado = enviado or coalesce(p_enviar, false),
      enviado_em = case when not enviado and coalesce(p_enviar, false) then now() else enviado_em end
    where id = v_id;
  else
    insert into pmestre_aplicacoes (respostas, nome, email, whatsapp, aluno, investimento, codigo, src, enviado, enviado_em)
    values (r, left(f_nome, 200), lower(left(f_email, 200)), left(f_zap, 30), left(f_aluno, 60), left(f_inv, 80),
            left(p_codigo, 40), left(p_src, 60), coalesce(p_enviar, false), case when p_enviar then now() end)
    returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.pmestre_salvar(uuid, jsonb, boolean, text, text) from public;
grant execute on function public.pmestre_salvar(uuid, jsonb, boolean, text, text) to anon;
