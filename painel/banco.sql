-- Painel da Sil · banco de dados (Supabase)
-- Rodar uma vez no SQL Editor do projeto. Pode rodar de novo sem estragar nada.
--
-- Segurança:
--  * Quem visita o site (chave pública) só consegue GRAVAR uma ficha nova. Não lê nada.
--  * Só a equipe (os e-mails da tabela "equipe": Sil e Thiago) lê e edita tudo.
--  * Desde 2026-12-25 existe o app das alunas (silpersonal.com/app). A aluna entra por
--    convite (Authentication > Users > Invite) ou, se o cadastro for ligado, criando a
--    própria conta. Em qualquer caso, não vê nada até a Sil liberar o app para o e-mail
--    dela no painel; e aí vê só o que é dela (funções app_minha_ficha e minhas_alunas,
--    e as regras aluna_le). Testado em 2026-12-25 com dados de teste desfeitos.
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

-- Avaliações livres (desde 2026-12-25) ------------------------------------
-- A Sil escolhe os testes de cada aluna. Cada linha é um teste num momento:
-- o nome que ela escreveu, o resultado, a unidade e se subir é melhor.
-- A tabela "placares" acima (testes fixos) ficou sem uso e não se apaga.
create table if not exists public.avaliacoes (
  id           uuid primary key default gen_random_uuid(),
  criado_em    timestamptz not null default now(),
  aluna_id     uuid not null references public.alunas(id),
  data         date not null default current_date,
  momento      text,                       -- Entrada, Semana 9, Fim do ciclo...
  teste        text not null check (char_length(teste) between 1 and 80),
  valor        numeric,
  unidade      text check (char_length(coalesce(unidade,'')) <= 20),
  subir_e_bom  boolean not null default true,
  obs          text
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

-- App das alunas (desde 2026-12-25) ----------------------------------------
alter table public.alunas    add column if not exists email text;
alter table public.alunas    add column if not exists app_liberado boolean not null default false;
alter table public.alunas    add column if not exists treino_atual text;
-- Retomar contato: por que pausou, não fechou ou quer mais pra frente, e o mês de chamar de novo
alter table public.alunas    add column if not exists lembrar_em  date;
alter table public.alunas    add column if not exists lembrar_obs text check (char_length(lembrar_obs) <= 500);
alter table public.registros add column if not exists visivel_aluna boolean not null default false;

-- Equipe: só quem está aqui usa o painel. Ninguém lê esta lista pelo site.
create table if not exists public.equipe (email text primary key);
insert into public.equipe (email) values
  ('thiagogbittencourt@hotmail.com'), ('siluanee@icloud.com')
  on conflict do nothing;

-- Treinos do app (desde 2026-12-25) ---------------------------------------
-- Biblioteca de exercícios (com o vídeo da Sil, quando ela gravar) e os treinos,
-- cada um com a lista dos exercícios em "itens". "feitos" é o que a aluna marca no app.
create table if not exists public.exercicios (
  id        uuid primary key default gen_random_uuid(),
  criado_em timestamptz not null default now(),
  nome      text not null check (char_length(nome) between 1 and 80),
  video_url text check (char_length(coalesce(video_url,'')) <= 300),
  dica      text check (char_length(coalesce(dica,'')) <= 800)
);
create table if not exists public.treinos (
  id        uuid primary key default gen_random_uuid(),
  criado_em timestamptz not null default now(),
  nome      text not null check (char_length(nome) between 1 and 60),
  grupo     text not null default 'Academia' check (char_length(grupo) between 1 and 40),
  descricao text check (char_length(coalesce(descricao,'')) <= 800),
  ordem     int  not null default 0,
  publicado boolean not null default false,
  itens     jsonb not null default '[]'::jsonb
            check (jsonb_typeof(itens) = 'array' and char_length(itens::text) <= 20000)
);
create table if not exists public.feitos (
  id           uuid primary key default gen_random_uuid(),
  criado_em    timestamptz not null default now(),
  aluna_id     uuid not null references public.alunas(id),
  treino_id    uuid not null references public.treinos(id),
  exercicio_id uuid references public.exercicios(id),
  data         date not null default current_date,
  carga_kg     numeric check (carga_kg is null or carga_kg between 0 and 500),
  reps         int check (reps is null or reps between 0 and 200)
);

-- Anamnese e treino individual (desde 2026-12-25) --------------------------
-- A aluna responde a anamnese no primeiro acesso ao app (só opções). No painel,
-- a Sil vê as respostas, uma sugestão de treino com o motivo, edita e envia:
-- o treino enviado é um "treinos" com aluna_id, que só aquela aluna vê.
create table if not exists public.anamneses (
  id        uuid primary key default gen_random_uuid(),
  criado_em timestamptz not null default now(),
  aluna_id  uuid not null references public.alunas(id),
  respostas jsonb not null check (jsonb_typeof(respostas) = 'object' and char_length(respostas::text) <= 8000)
);
alter table public.treinos add column if not exists aluna_id   uuid references public.alunas(id);
alter table public.treinos add column if not exists motivo     text check (char_length(coalesce(motivo,'')) <= 4000);
alter table public.treinos add column if not exists enviado_em timestamptz;

-- Contrato aceito pelo site (desde 2026-12-25) ------------------------------
-- A aluna lê o contrato em silpersonal.com/contrato, preenche os dados e aceita
-- digitando o nome. O site só grava (não lê nada). A Sil vê no painel e marca
-- quando o pagamento caiu. Data do aceite e pagamento: só o banco e a Sil.
create table if not exists public.contratos (
  id            uuid primary key default gen_random_uuid(),
  criado_em     timestamptz not null default now(),
  codigo        text check (char_length(codigo) <= 12),
  nome          text not null check (char_length(nome) between 3 and 80),
  cpf           text not null check (cpf ~ '^[0-9]{11}$'),
  whatsapp      text check (char_length(whatsapp) <= 20),
  endereco      text check (char_length(endereco) <= 200),
  plano         text not null check (char_length(plano) <= 60),
  valor_mensal  numeric check (valor_mensal between 0 and 5000),
  inicio        text check (char_length(inicio) <= 60),
  forma         text not null check (forma in ('pix','dinheiro')),
  imagem        boolean not null default false,
  assinatura    text not null check (char_length(assinatura) between 3 and 80),
  versao        text not null check (char_length(versao) <= 20),
  navegador     text check (char_length(navegador) <= 300),
  pago_em       date,
  pago_obs      text check (char_length(pago_obs) <= 200)
);
alter table public.contratos add column if not exists turma text check (char_length(turma) <= 120);

-- Os treinos A, B e C aprovados pela Sil em 2026-12-23 (fase Base), como rascunho.
-- Só entra se ainda não existe nenhum treino. Ela publica pelo painel.
do $$ begin
  if exists (select 1 from public.treinos) then return; end if;
  insert into public.exercicios (nome)
  select n from unnest(array['Agachamento com halter','Remada baixa','Elevação pélvica',
    'Supino com halteres ou na máquina','Prancha','Levantamento terra romeno com halteres',
    'Puxada frontal','Passada','Desenvolvimento com halteres','Dead bug','Leg press',
    'Remada com um braço','Abdução','Flexão de braço adaptada','Carregar halteres andando']) n
  where not exists (select 1 from public.exercicios x where x.nome = n);

  insert into public.treinos (nome, grupo, descricao, ordem, itens)
  select o.treino, 'Academia',
         'Fase Base (semanas 1 a 4): 2 séries de 12 a 15, leve, sobrando 3 ou 4 repetições. Foco em técnica.',
         o.tord,
         jsonb_agg(jsonb_build_object('exercicio_id', x.id, 'series', '2',
                   'reps', o.reps, 'obs', o.obs) order by o.ord)
  from (values
    ('Treino A',1,1,'Agachamento com halter','12 a 15','Começando do zero: sentar e levantar do banco.'),
    ('Treino A',1,2,'Remada baixa','12 a 15',''),
    ('Treino A',1,3,'Elevação pélvica','12 a 15',''),
    ('Treino A',1,4,'Supino com halteres ou na máquina','12 a 15',''),
    ('Treino A',1,5,'Prancha','','O tempo, a Sil combina contigo.'),
    ('Treino B',2,1,'Levantamento terra romeno com halteres','12 a 15',''),
    ('Treino B',2,2,'Puxada frontal','12 a 15',''),
    ('Treino B',2,3,'Passada','12 a 15','Começando do zero: leg press no lugar.'),
    ('Treino B',2,4,'Desenvolvimento com halteres','12 a 15',''),
    ('Treino B',2,5,'Dead bug','12 a 15',''),
    ('Treino C',3,1,'Leg press','12 a 15',''),
    ('Treino C',3,2,'Remada com um braço','12 a 15',''),
    ('Treino C',3,3,'Abdução','12 a 15',''),
    ('Treino C',3,4,'Flexão de braço adaptada','12 a 15','Começando do zero: flexão na parede.'),
    ('Treino C',3,5,'Carregar halteres andando','','A distância, a Sil combina contigo.')
  ) o(treino, tord, ord, nome, reps, obs)
  join public.exercicios x on x.nome = o.nome
  group by o.treino, o.tord;
end $$;

-- Atualizado_em automático -------------------------------------------------
create or replace function public.toca_atualizado() returns trigger
language plpgsql as $$ begin new.atualizado_em = now(); return new; end $$;
drop trigger if exists alunas_atualizado on public.alunas;
create trigger alunas_atualizado before update on public.alunas
  for each row execute function public.toca_atualizado();

-- Regras de acesso ---------------------------------------------------------
alter table public.turmas     enable row level security;
alter table public.alunas     enable row level security;
alter table public.placares   enable row level security;
alter table public.registros  enable row level security;
alter table public.avaliacoes enable row level security;
alter table public.exercicios enable row level security;
alter table public.treinos    enable row level security;
alter table public.feitos     enable row level security;
alter table public.anamneses  enable row level security;
alter table public.contratos  enable row level security;
alter table public.equipe     enable row level security;   -- sem regra: ninguém lê pelo site

-- Quem está logado é da equipe?
create or replace function public.is_equipe() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.equipe
                 where lower(email) = lower(coalesce(auth.jwt()->>'email','')));
$$;

-- As fichas da aluna logada (só se a Sil liberou o app para o e-mail dela)
create or replace function public.minhas_alunas() returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from public.alunas
  where app_liberado and email is not null
    and lower(email) = lower(coalesce(auth.jwt()->>'email',''));
$$;

-- O que a aluna vê de si mesma. Fica de fora o que é só da Sil
-- (observações, liberação médica, status, WhatsApp, caneta).
drop function if exists public.app_minha_ficha();
create function public.app_minha_ficha()
returns table (id uuid, nome text, objetivo text, foco text, regiao text, nivel text,
               plano text, dias text[], horarios text[], inicio_em date, treino_atual text,
               turma text, turma_dias text[], turma_horario text, ficha_em timestamptz)
language sql stable security definer set search_path = public as $$
  select a.id, a.nome, a.objetivo, a.foco, a.regiao, a.nivel, a.plano, a.dias, a.horarios,
         a.inicio_em, a.treino_atual, t.nome, t.dias, t.horario, a.criado_em
  from public.alunas a left join public.turmas t on t.id = a.turma_id
  where a.id in (select public.minhas_alunas());
$$;

revoke all on function public.is_equipe()       from public, anon;
revoke all on function public.minhas_alunas()   from public, anon;
revoke all on function public.app_minha_ficha() from public, anon;
grant execute on function public.is_equipe()       to authenticated;
grant execute on function public.minhas_alunas()   to authenticated;
grant execute on function public.app_minha_ficha() to authenticated;

-- Visitante do site: só grava ficha nova, curta, sem poder preencher o que é da Sil.
drop policy if exists ficha_publica on public.alunas;
create policy ficha_publica on public.alunas for insert to anon
  with check (status = 'nova' and turma_id is null
              and char_length(coalesce(nome,'')) <= 60 and char_length(coalesce(whatsapp,'')) <= 20
              and objetivo is null and observacoes is null and liberacao_medica = false
              and inicio_em is null
              and email is null and app_liberado = false and treino_atual is null
              and lembrar_em is null and lembrar_obs is null
              and char_length(coalesce(codigo,'') || coalesce(foco,'') || coalesce(regiao,'')
                  || coalesce(caneta,'') || coalesce(nivel,'') || coalesce(plano,'')
                  || coalesce(inicio,'')) <= 600
              and coalesce(array_length(dias,1),0) <= 7
              and coalesce(array_length(horarios,1),0) <= 12);

-- A equipe (Sil e Thiago, logados): lê e edita tudo. Sem apagar.
-- Antes de 2026-12-25 bastava estar logado; agora é preciso estar na lista "equipe".
do $$ declare t text; begin
  foreach t in array array['turmas','alunas','placares','registros','avaliacoes','exercicios','treinos','feitos','anamneses','contratos'] loop
    execute format('drop policy if exists sil_le on public.%I', t);
    execute format('drop policy if exists sil_grava on public.%I', t);
    execute format('drop policy if exists sil_edita on public.%I', t);
    execute format('create policy sil_le on public.%I for select to authenticated using (public.is_equipe())', t);
    execute format('create policy sil_grava on public.%I for insert to authenticated with check (public.is_equipe())', t);
    execute format('create policy sil_edita on public.%I for update to authenticated using (public.is_equipe()) with check (public.is_equipe())', t);
  end loop;
end $$;

-- A aluna (logada, com o app liberado): só lê o que é dela.
drop policy if exists aluna_le on public.avaliacoes;
create policy aluna_le on public.avaliacoes for select to authenticated
  using (aluna_id in (select public.minhas_alunas()));
drop policy if exists aluna_le on public.registros;
create policy aluna_le on public.registros for select to authenticated
  using (aluna_id in (select public.minhas_alunas()) and (tipo = 'carga' or visivel_aluna));

-- Treinos: a aluna com o app liberado vê os publicados e a biblioteca de exercícios.
drop policy if exists aluna_le on public.treinos;
create policy aluna_le on public.treinos for select to authenticated
  using (publicado and ((aluna_id is null and exists (select 1 from public.minhas_alunas()))
                        or aluna_id in (select public.minhas_alunas())));
-- Anamnese: a aluna vê e manda só a dela.
drop policy if exists aluna_le on public.anamneses;
create policy aluna_le on public.anamneses for select to authenticated
  using (aluna_id in (select public.minhas_alunas()));
drop policy if exists aluna_manda on public.anamneses;
create policy aluna_manda on public.anamneses for insert to authenticated
  with check (aluna_id in (select public.minhas_alunas()));
drop policy if exists aluna_le on public.exercicios;
create policy aluna_le on public.exercicios for select to authenticated
  using (exists (select 1 from public.minhas_alunas()));
-- O que ela marca como feito: vê, marca e desmarca só os dela, e só perto de hoje.
drop policy if exists aluna_le on public.feitos;
create policy aluna_le on public.feitos for select to authenticated
  using (aluna_id in (select public.minhas_alunas()));
drop policy if exists aluna_marca on public.feitos;
create policy aluna_marca on public.feitos for insert to authenticated
  with check (aluna_id in (select public.minhas_alunas())
              and data between current_date - 1 and current_date + 1);
drop policy if exists aluna_desmarca on public.feitos;
create policy aluna_desmarca on public.feitos for delete to authenticated
  using (aluna_id in (select public.minhas_alunas()) and data >= current_date - 1);

grant insert on public.alunas to anon;
-- Contrato: o site grava só os campos da aluna; data do aceite e pagamento ficam com o banco e a Sil.
drop policy if exists contrato_publico on public.contratos;
create policy contrato_publico on public.contratos for insert to anon
  with check (pago_em is null and pago_obs is null);
revoke all on public.contratos from anon;
grant insert (codigo, nome, cpf, whatsapp, endereco, plano, valor_mensal, inicio, turma, forma, imagem, assinatura, versao, navegador)
  on public.contratos to anon;
grant select, insert, update on public.turmas, public.alunas, public.placares, public.registros, public.avaliacoes,
  public.exercicios, public.treinos, public.feitos, public.anamneses, public.contratos to authenticated;
grant delete on public.feitos to authenticated;   -- só a regra aluna_desmarca deixa apagar
