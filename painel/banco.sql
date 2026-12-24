-- Painel da Sil · banco de dados (Supabase)
-- Rodar uma vez no SQL Editor do projeto. Pode rodar de novo sem estragar nada.
--
-- Segurança:
--  * Quem visita o site (chave pública) só consegue GRAVAR uma ficha nova. Não lê nada.
--  * Só quem faz login (a Sil) lê e edita. O cadastro público fica desligado no painel
--    do Supabase (Authentication > Sign In / Providers > Allow new users to sign up: OFF),
--    então a única conta que existe é a dela.
--  * Nada se apaga pelo painel: aluna sai de cena mudando o status.

create extension if not exists pgcrypto;

-- Turmas -------------------------------------------------------------------
create table if not exists public.turmas (
  id          uuid primary key default gen_random_uuid(),
  criado_em   timestamptz not null default now(),
  nome        text not null,
  dias        text[] not null default '{}',
  horario     text,
  vagas       int  not null default 10,
  ativa       boolean not null default true
);

-- Alunas (cada ficha vira uma linha; o status diz em que pé está) ----------
create table if not exists public.alunas (
  id           uuid primary key default gen_random_uuid(),
  criado_em    timestamptz not null default now(),
  codigo       text,
  status       text not null default 'nova'
               check (status in ('nova','conversando','aluna','pausada','nao_fechou')),
  -- respostas da ficha
  foco         text,
  regiao       text,
  caneta       text,
  nivel        text,
  plano        text,
  inicio       text,
  dias         text[] not null default '{}',
  horarios     text[] not null default '{}',
  consentimento boolean not null default false,
  -- o que a Sil completa
  nome         text,
  whatsapp     text,
  idade        int check (idade between 10 and 110),
  turma_id     uuid references public.turmas(id),
  objetivo     text,
  liberacao_medica boolean not null default false,
  inicio_em    date,
  observacoes  text,
  atualizado_em timestamptz not null default now()
);

-- Placar (entrada, semana 9, fim do ciclo...) -------------------------------
create table if not exists public.placares (
  id            uuid primary key default gen_random_uuid(),
  criado_em     timestamptz not null default now(),
  aluna_id      uuid not null references public.alunas(id),
  data          date not null default current_date,
  momento       text,              -- Entrada, Semana 9, Fim do ciclo
  sentar_levantar int,             -- repetições em 30 s
  prancha_s     int,               -- segundos
  leg_press_kg  numeric,           -- carga para 10 repetições
  puxada_kg     numeric,           -- carga para 10 repetições
  forca_mao_kg  numeric,           -- se houver dinamômetro
  peso_kg       numeric,           -- opcional
  cintura_cm    numeric,           -- opcional
  obs           text
);

-- Acompanhamento: cargas e anotações do dia a dia --------------------------
create table if not exists public.registros (
  id          uuid primary key default gen_random_uuid(),
  criado_em   timestamptz not null default now(),
  aluna_id    uuid not null references public.alunas(id),
  data        date not null default current_date,
  tipo        text not null check (tipo in ('carga','nota')),
  exercicio   text,
  carga_kg    numeric,
  reps        int,
  texto       text
);

-- Para quem rodou a versão anterior deste arquivo
alter table public.alunas add column if not exists idade int check (idade between 10 and 110);

-- Atualizado_em automático -------------------------------------------------
create or replace function public.toca_atualizado() returns trigger
language plpgsql as $$ begin new.atualizado_em = now(); return new; end $$;
drop trigger if exists alunas_atualizado on public.alunas;
create trigger alunas_atualizado before update on public.alunas
  for each row execute function public.toca_atualizado();

-- Regras de acesso ---------------------------------------------------------
alter table public.turmas    enable row level security;
alter table public.alunas    enable row level security;
alter table public.placares  enable row level security;
alter table public.registros enable row level security;

-- Visitante do site: só grava ficha nova, curta, sem poder preencher o que é da Sil.
drop policy if exists ficha_publica on public.alunas;
create policy ficha_publica on public.alunas for insert to anon
  with check (status = 'nova' and turma_id is null
              and char_length(coalesce(nome,'')) <= 60 and char_length(coalesce(whatsapp,'')) <= 20
              and objetivo is null and observacoes is null and liberacao_medica = false
              and inicio_em is null
              and char_length(coalesce(codigo,'') || coalesce(foco,'') || coalesce(regiao,'')
                  || coalesce(caneta,'') || coalesce(nivel,'') || coalesce(plano,'')
                  || coalesce(inicio,'')) <= 600
              and coalesce(array_length(dias,1),0) <= 7
              and coalesce(array_length(horarios,1),0) <= 12);

-- A Sil (logada): lê e edita tudo. Sem apagar.
do $$ declare t text; begin
  foreach t in array array['turmas','alunas','placares','registros'] loop
    execute format('drop policy if exists sil_le on public.%I', t);
    execute format('drop policy if exists sil_grava on public.%I', t);
    execute format('drop policy if exists sil_edita on public.%I', t);
    execute format('create policy sil_le on public.%I for select to authenticated using (true)', t);
    execute format('create policy sil_grava on public.%I for insert to authenticated with check (true)', t);
    execute format('create policy sil_edita on public.%I for update to authenticated using (true) with check (true)', t);
  end loop;
end $$;

grant insert on public.alunas to anon;
grant select, insert, update on public.turmas, public.alunas, public.placares, public.registros to authenticated;
