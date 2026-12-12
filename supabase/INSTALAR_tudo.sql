-- Subhero: instalação completa do banco (cole tudo no SQL Editor do Supabase e clique em Run).

-- ===== supabase/migrations/0001_schema.sql =====
-- Subhero: tabelas.
-- Regras de negócio que precisam valer sempre (preço, total, numeração, status) ficam no banco.

create table perfis (
  id      uuid primary key references auth.users (id) on delete cascade,
  usuario text not null unique check (usuario ~ '^[a-z0-9._-]{3,30}$'),
  nome    text not null check (length(trim(nome)) > 0),
  papel   text not null check (papel in ('admin', 'balconista')),
  ativo   boolean not null default true
);

create table produtos (
  id        uuid primary key default gen_random_uuid(),
  nome      text not null check (length(trim(nome)) > 0),
  categoria text not null check (categoria in ('Baguettes', 'Monte seu Subhero', 'Adicionais', 'Molhos', 'Saladas', 'Batata', 'Bebidas')),
  preco     numeric(10, 2) check (preco >= 0),
  preco_m   numeric(10, 2) check (preco_m >= 0),
  preco_g   numeric(10, 2) check (preco_g >= 0),
  ativo     boolean not null default true,
  descricao text not null default '',
  criado_em timestamptz not null default now(),
  -- Itens com tamanho têm preço 15cm (M) e 30cm (G); os demais têm preço único.
  check (
    (categoria in ('Baguettes', 'Monte seu Subhero', 'Adicionais', 'Molhos', 'Saladas') and preco_m is not null and preco_g is not null and preco is null)
    or (categoria in ('Batata', 'Bebidas') and preco is not null and preco_m is null and preco_g is null)
  )
);

create table pedidos (
  id                   uuid primary key default gen_random_uuid(),
  numero               int not null,
  dia                  date not null default (now() at time zone 'America/Sao_Paulo')::date,
  cliente              text not null default '',
  tipo                 text not null check (tipo in ('Retirada', 'Entrega')),
  pagamento            text not null check (pagamento in ('Dinheiro', 'Pix', 'Cartão')),
  observacao           text not null default '',
  telefone             text not null check (telefone ~ '^[0-9]{10,11}$'),
  endereco_rua         text,
  endereco_numero      text,
  endereco_bairro      text,
  endereco_complemento text,
  endereco_referencia  text,
  status               text not null default 'recebido'
                       check (status in ('recebido', 'preparando', 'pronto', 'entregue', 'cancelado')),
  total                numeric(10, 2) not null default 0,
  criado_em            timestamptz not null default now(),
  atualizado_por       uuid references perfis (id),
  unique (dia, numero),
  -- Entrega sempre tem rua, número e bairro.
  check (tipo <> 'Entrega' or (endereco_rua <> '' and endereco_numero <> '' and endereco_bairro <> ''))
);

create table itens_pedido (
  id             uuid primary key default gen_random_uuid(),
  pedido_id      uuid not null references pedidos (id) on delete cascade,
  produto_id     uuid not null references produtos (id) on delete restrict,
  nome_snapshot  text not null,
  tamanho        text check (tamanho in ('M', 'G')),
  quantidade     int not null check (quantidade between 1 and 50),
  preco_unitario numeric(10, 2) not null
);
create index itens_pedido_pedido on itens_pedido (pedido_id);

create table log_acoes (
  id          bigint generated always as identity primary key,
  quando      timestamptz not null default now(),
  perfil_id   uuid references perfis (id),
  acao        text not null check (acao in (
                'pedido_criado', 'status_alterado', 'pedido_cancelado',
                'produto_criado', 'produto_editado', 'produto_excluido', 'preco_alterado')),
  entidade    text not null,
  entidade_id text not null,
  detalhes    jsonb not null default '{}'
);
create index log_acoes_quando on log_acoes (quando desc);

-- Último número de pedido usado em cada dia (a numeração recomeça todo dia).
create table contador_dia (
  dia    date primary key,
  ultimo int not null
);

-- ===== supabase/migrations/0002_funcoes.sql =====
-- Funções chamadas pelo app. "security definer" = roda com permissão do dono da função,
-- então o visitante consegue criar pedido sem ter acesso direto às tabelas.

-- Cria um pedido completo (pedido + itens) de uma vez. Preços e total vêm do banco, nunca do aparelho.
create function criar_pedido(
  p_tipo text,
  p_pagamento text,
  p_cliente text,
  p_observacao text,
  p_telefone text,
  p_endereco jsonb,
  p_itens jsonb,
  p_id uuid default null -- gerado pelo aparelho; reenviar com o mesmo id não duplica o pedido
) returns table (id uuid, numero int)
language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_item     jsonb;
  v_produto  produtos;
  v_tamanho  text;
  v_qtd      int;
  v_preco    numeric(10, 2);
  v_total    numeric(10, 2) := 0;
  v_itens    jsonb := '[]';
  v_dia      date := (now() at time zone 'America/Sao_Paulo')::date;
  v_numero   int;
  v_id       uuid;
  v_entrega  boolean := p_tipo = 'Entrega';
begin
  -- Mesmo pedido enviado de novo (a internet caiu antes da resposta): devolve o que já foi gravado.
  if p_id is not null then
    select pedidos.id, pedidos.numero into v_id, v_numero from pedidos where pedidos.id = p_id;
    if found then
      id := v_id;
      numero := v_numero;
      return next;
      return;
    end if;
  end if;

  if length(coalesce(p_cliente, '')) > 80
     or length(coalesce(p_observacao, '')) > 300
     or length(coalesce(p_endereco ->> 'rua', '')) > 120
     or length(coalesce(p_endereco ->> 'numero', '')) > 20
     or length(coalesce(p_endereco ->> 'bairro', '')) > 80
     or length(coalesce(p_endereco ->> 'complemento', '')) > 120
     or length(coalesce(p_endereco ->> 'referencia', '')) > 120 then
    raise exception 'TEXTO_LONGO';
  end if;

  if coalesce(p_telefone, '') !~ '^[0-9]{10,11}$' then
    raise exception 'TELEFONE_INVALIDO';
  end if;

  if v_entrega and (
       coalesce(trim(p_endereco ->> 'rua'), '') = ''
    or coalesce(trim(p_endereco ->> 'numero'), '') = ''
    or coalesce(trim(p_endereco ->> 'bairro'), '') = '') then
    raise exception 'ENDERECO_INCOMPLETO';
  end if;

  if p_itens is null or jsonb_typeof(p_itens) <> 'array' or jsonb_array_length(p_itens) = 0 then
    raise exception 'ITENS_VAZIOS';
  end if;

  -- Valida cada item e calcula o preço com os valores atuais do cardápio.
  for v_item in select * from jsonb_array_elements(p_itens) loop
    select * into v_produto from produtos where produtos.id = (v_item ->> 'produto_id')::uuid;
    if not found or not v_produto.ativo then
      raise exception 'ITEM_INDISPONIVEL:%', coalesce(v_produto.nome, 'item');
    end if;

    v_qtd := (v_item ->> 'quantidade')::int;
    if v_qtd is null or v_qtd < 1 or v_qtd > 50 then
      raise exception 'QUANTIDADE_INVALIDA';
    end if;

    v_tamanho := nullif(v_item ->> 'tamanho', '');
    if v_produto.categoria in ('Baguettes', 'Monte seu Subhero', 'Adicionais', 'Molhos', 'Saladas') then
      if v_tamanho is null or v_tamanho not in ('M', 'G') then
        raise exception 'TAMANHO_INVALIDO:%', v_produto.nome;
      end if;
      v_preco := case v_tamanho when 'M' then v_produto.preco_m else v_produto.preco_g end;
    else
      if v_tamanho is not null then
        raise exception 'TAMANHO_INVALIDO:%', v_produto.nome;
      end if;
      v_preco := v_produto.preco;
    end if;

    v_total := v_total + v_preco * v_qtd;
    v_itens := v_itens || jsonb_build_object(
      'produto_id', v_produto.id, 'nome', v_produto.nome,
      'tamanho', v_tamanho, 'quantidade', v_qtd, 'preco', v_preco);
  end loop;

  -- Próximo número do dia, sem repetir mesmo com dois pedidos ao mesmo tempo.
  insert into contador_dia (dia, ultimo) values (v_dia, 1)
  on conflict (dia) do update set ultimo = contador_dia.ultimo + 1
  returning ultimo into v_numero;

  insert into pedidos (
    id, numero, dia, cliente, tipo, pagamento, observacao, telefone,
    endereco_rua, endereco_numero, endereco_bairro, endereco_complemento, endereco_referencia,
    total, atualizado_por)
  values (
    coalesce(p_id, gen_random_uuid()), v_numero, v_dia, coalesce(trim(p_cliente), ''), p_tipo, p_pagamento, coalesce(trim(p_observacao), ''), p_telefone,
    case when v_entrega then trim(p_endereco ->> 'rua') end,
    case when v_entrega then trim(p_endereco ->> 'numero') end,
    case when v_entrega then trim(p_endereco ->> 'bairro') end,
    case when v_entrega then coalesce(trim(p_endereco ->> 'complemento'), '') end,
    case when v_entrega then coalesce(trim(p_endereco ->> 'referencia'), '') end,
    v_total, auth.uid())
  returning pedidos.id into v_id;

  insert into itens_pedido (pedido_id, produto_id, nome_snapshot, tamanho, quantidade, preco_unitario)
  select v_id, (i ->> 'produto_id')::uuid, i ->> 'nome', i ->> 'tamanho', (i ->> 'quantidade')::int, (i ->> 'preco')::numeric
  from jsonb_array_elements(v_itens) as i;

  id := v_id;
  numero := v_numero;
  return next;
end $$;

revoke execute on function criar_pedido(text, text, text, text, text, jsonb, jsonb, uuid) from public;
grant execute on function criar_pedido(text, text, text, text, text, jsonb, jsonb, uuid) to anon, authenticated;

-- Papel do usuário logado ('admin' ou 'balconista'), ou nulo se não tem perfil ativo.
create function papel_atual() returns text
language sql stable security definer set search_path = public as $$
  select papel from perfis where id = auth.uid() and ativo
$$;

-- Login por usuário: devolve o e-mail daquele usuário (só dele), para o app autenticar.
-- Usuário inexistente ou desativado devolve nulo.
create function email_do_usuario(p_usuario text) returns text
language sql stable security definer set search_path = public, auth as $$
  select u.email
  from perfis p join auth.users u on u.id = p.id
  where p.usuario = lower(trim(p_usuario)) and p.ativo
$$;

-- O cliente acompanha o próprio pedido pelo id (uuid aleatório que só o aparelho dele conhece).
create function obter_pedido_cliente(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', p.id,
    'numero', p.numero,
    'tipo', p.tipo,
    'status', p.status,
    'total', p.total,
    'criado_em', p.criado_em,
    'cliente', p.cliente,
    'telefone', p.telefone,
    'pagamento', p.pagamento,
    'observacao', p.observacao,
    'endereco', case when p.tipo = 'Entrega' then jsonb_build_object(
      'rua', p.endereco_rua, 'numero', p.endereco_numero, 'bairro', p.endereco_bairro,
      'complemento', p.endereco_complemento, 'referencia', p.endereco_referencia) else 'null'::jsonb end,
    'itens', coalesce((
      select jsonb_agg(jsonb_build_object(
        'nome', i.nome_snapshot, 'tamanho', i.tamanho, 'quantidade', i.quantidade,
        'preco_unitario', i.preco_unitario) order by i.nome_snapshot)
      from itens_pedido i where i.pedido_id = p.id), '[]'::jsonb))
  from pedidos p where p.id = p_id
$$;

grant execute on function papel_atual() to anon, authenticated;
grant execute on function email_do_usuario(text) to anon, authenticated;
grant execute on function obter_pedido_cliente(uuid) to anon, authenticated;

-- Muda o status de um pedido. Só equipe ativa; só as transições permitidas (iguais às do app).
create function alterar_status(p_pedido uuid, p_novo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_atual text;
begin
  if papel_atual() is null then
    raise exception 'SEM_PERMISSAO';
  end if;

  select status into v_atual from pedidos where id = p_pedido for update;
  if not found then
    raise exception 'PEDIDO_NAO_ENCONTRADO';
  end if;

  if not (
       (v_atual = 'recebido'   and p_novo in ('preparando', 'cancelado'))
    or (v_atual = 'preparando' and p_novo in ('pronto', 'cancelado'))
    or (v_atual = 'pronto'     and p_novo = 'entregue')) then
    raise exception 'TRANSICAO_INVALIDA';
  end if;

  update pedidos set status = p_novo, atualizado_por = auth.uid() where id = p_pedido;
end $$;

revoke execute on function alterar_status(uuid, text) from public;
grant execute on function alterar_status(uuid, text) to anon, authenticated;

-- ===== supabase/migrations/0003_rls.sql =====
-- Regras de acesso (Row Level Security). Valem para qualquer acesso pela chave pública do app.
-- Resumo: visitante vê só o cardápio ativo; balconista vê pedidos e cardápio; admin vê tudo e edita o cardápio.
-- Ninguém grava pedidos, status ou log direto nas tabelas: só pelas funções do banco.

alter table perfis       enable row level security;
alter table produtos     enable row level security;
alter table pedidos      enable row level security;
alter table itens_pedido enable row level security;
alter table log_acoes    enable row level security;
alter table contador_dia enable row level security;

-- perfis: cada um vê o próprio; admin vê todos.
create policy perfis_ler on perfis for select
  using (id = auth.uid() or papel_atual() = 'admin');

-- produtos: cardápio ativo é público; equipe vê tudo; só admin altera.
create policy produtos_ler on produtos for select
  using (ativo or papel_atual() is not null);
create policy produtos_criar on produtos for insert
  with check (papel_atual() = 'admin');
create policy produtos_editar on produtos for update
  using (papel_atual() = 'admin') with check (papel_atual() = 'admin');
create policy produtos_excluir on produtos for delete
  using (papel_atual() = 'admin');

-- pedidos e itens: só a equipe lê. Criação via criar_pedido, status via alterar_status.
create policy pedidos_ler on pedidos for select
  using (papel_atual() is not null);
create policy itens_ler on itens_pedido for select
  using (papel_atual() is not null);

-- log: só admin lê; escrito apenas pelos triggers do banco.
create policy log_ler on log_acoes for select
  using (papel_atual() = 'admin');

-- contador_dia: sem políticas = ninguém acessa pelo app (só criar_pedido).

-- ===== supabase/migrations/0004_log.sql =====
-- Log de ações: gravado pelo próprio banco a cada mudança, então não dá para "pular" pelo app.

-- Quem está agindo (só se tiver perfil; visitante fica nulo).
create function perfil_do_usuario() returns uuid
language sql stable security definer set search_path = public as $$
  select id from perfis where id = auth.uid()
$$;

create function registrar_log_produto() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_acao text;
  v_id   uuid;
begin
  if tg_op = 'INSERT' then
    v_acao := 'produto_criado';  v_id := new.id;
  elsif tg_op = 'DELETE' then
    v_acao := 'produto_excluido'; v_id := old.id;
  elsif new.preco is distinct from old.preco
     or new.preco_m is distinct from old.preco_m
     or new.preco_g is distinct from old.preco_g then
    v_acao := 'preco_alterado';  v_id := new.id;
  else
    v_acao := 'produto_editado'; v_id := new.id;
  end if;

  insert into log_acoes (perfil_id, acao, entidade, entidade_id, detalhes)
  values (perfil_do_usuario(), v_acao, 'produtos', v_id::text,
          jsonb_build_object(
            'antes',  case when tg_op = 'INSERT' then null else to_jsonb(old) end,
            'depois', case when tg_op = 'DELETE' then null else to_jsonb(new) end));
  return null;
end $$;

create trigger log_produtos
  after insert or update or delete on produtos
  for each row execute function registrar_log_produto();

create function registrar_log_pedido() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into log_acoes (perfil_id, acao, entidade, entidade_id, detalhes)
    values (perfil_do_usuario(), 'pedido_criado', 'pedidos', new.id::text,
            jsonb_build_object('antes', null, 'depois', to_jsonb(new)));
  elsif new.status is distinct from old.status then
    insert into log_acoes (perfil_id, acao, entidade, entidade_id, detalhes)
    values (perfil_do_usuario(),
            case when new.status = 'cancelado' then 'pedido_cancelado' else 'status_alterado' end,
            'pedidos', new.id::text,
            jsonb_build_object('antes', to_jsonb(old), 'depois', to_jsonb(new)));
    -- Avisa a tela do cliente (canal público cujo nome tem o id aleatório do pedido).
    perform realtime.send(jsonb_build_object('status', new.status), 'status', 'pedido:' || new.id, false);
  end if;
  return null;
end $$;

create trigger log_pedidos
  after insert or update of status on pedidos
  for each row execute function registrar_log_pedido();

-- A tela do atendente escuta inserções e mudanças em pedidos (Supabase Realtime).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table pedidos;
  end if;
end $$;

-- ===== supabase/migrations/0005_grants.sql =====
-- Permissões nas tabelas, explícitas (não dependem do padrão de cada projeto Supabase).
-- A RLS (0003) continua decidindo QUAIS linhas cada um vê; aqui decidimos QUAIS operações existem.

revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

-- Cardápio: todos leem (a RLS mostra só os ativos para o visitante); a equipe altera (a RLS libera só o admin).
grant select on produtos to anon, authenticated;
grant insert, update, delete on produtos to authenticated;

-- Pedidos, itens, log e perfis: só a equipe lê. Ninguém grava direto: só pelas funções do banco.
grant select on pedidos, itens_pedido, log_acoes, perfis to authenticated;

-- contador_dia: nenhum acesso pelo app.

-- Funções internas (triggers e auxiliares) não ficam disponíveis pela API.
revoke execute on function perfil_do_usuario() from public, anon, authenticated;
revoke execute on function registrar_log_produto() from public, anon, authenticated;
revoke execute on function registrar_log_pedido() from public, anon, authenticated;

-- ===== supabase/migrations/0006_pagamento_debito_credito.sql =====
-- Separa "Cartão" em "Débito" e "Crédito".
-- Pedidos antigos com "Cartão" (só os de teste, antes da loja usar) viram "Crédito".
alter table pedidos drop constraint pedidos_pagamento_check;
update pedidos set pagamento = 'Crédito' where pagamento = 'Cartão';
alter table pedidos add constraint pedidos_pagamento_check
  check (pagamento in ('Dinheiro', 'Pix', 'Débito', 'Crédito'));

-- ===== supabase/migrations/0007_horarios_etapas.sql =====
-- Hora em que cada etapa do pedido começou, para o cliente ver no acompanhamento.
-- Seguro de rodar com a loja aberta: só acrescenta colunas vazias e uma regra automática.
alter table pedidos
  add column if not exists preparando_em timestamptz,
  add column if not exists pronto_em     timestamptz,
  add column if not exists entregue_em   timestamptz,
  add column if not exists cancelado_em  timestamptz;

-- Quando o status muda, grava a hora da nova etapa.
create or replace function marcar_horario_status() returns trigger
language plpgsql as $$
begin
  if new.status is distinct from old.status then
    case new.status
      when 'preparando' then new.preparando_em := now();
      when 'pronto'     then new.pronto_em     := now();
      when 'entregue'   then new.entregue_em   := now();
      when 'cancelado'  then new.cancelado_em  := now();
      else null;
    end case;
  end if;
  return new;
end $$;

drop trigger if exists horario_status on pedidos;
create trigger horario_status
  before update of status on pedidos
  for each row execute function marcar_horario_status();

-- A tela do cliente passa a receber os horários (mesma função, com três campos a mais).
create or replace function obter_pedido_cliente(p_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', p.id,
    'numero', p.numero,
    'tipo', p.tipo,
    'status', p.status,
    'total', p.total,
    'criado_em', p.criado_em,
    'preparando_em', p.preparando_em,
    'pronto_em', p.pronto_em,
    'entregue_em', p.entregue_em,
    'cliente', p.cliente,
    'telefone', p.telefone,
    'pagamento', p.pagamento,
    'observacao', p.observacao,
    'endereco', case when p.tipo = 'Entrega' then jsonb_build_object(
      'rua', p.endereco_rua, 'numero', p.endereco_numero, 'bairro', p.endereco_bairro,
      'complemento', p.endereco_complemento, 'referencia', p.endereco_referencia) else 'null'::jsonb end,
    'itens', coalesce((
      select jsonb_agg(jsonb_build_object(
        'nome', i.nome_snapshot, 'tamanho', i.tamanho, 'quantidade', i.quantidade,
        'preco_unitario', i.preco_unitario) order by i.nome_snapshot)
      from itens_pedido i where i.pedido_id = p.id), '[]'::jsonb))
  from pedidos p where p.id = p_id
$$;

-- ===== supabase/seed.sql =====
-- Cardápio inicial da Subhero (cardápio impresso de dez/2026). preco_m = 15cm, preco_g = 30cm.
insert into produtos (nome, categoria, preco, preco_m, preco_g, descricao) values
  ('Steak Cheddar',               'Baguettes', null, 24.99, 43.99, 'Baguette, steak de frango empanado, cheddar, salada e molhos à sua escolha.'),
  ('Burguer Cheddar Bacon',       'Baguettes', null, 30.99, 49.99, 'Baguette, hambúrguer de fraldinha, cheddar, bacon, salada e molhos à sua escolha.'),
  ('Burguer Queijo Prato Bacon',  'Baguettes', null, 30.99, 49.99, 'Baguette, hambúrguer de fraldinha, queijo prato, bacon, salada e molhos à sua escolha.'),
  ('Frango com Creamcheese',      'Baguettes', null, 24.99, 43.99, 'Baguette, frango desfiado, creamcheese, salada e molhos à sua escolha.'),
  ('Peito de Peru com Mussarela', 'Baguettes', null, 24.99, 43.99, 'Baguette, peito de peru, mussarela, salada e molhos à sua escolha.'),
  ('Pernil com Catupiry',         'Baguettes', null, 24.99, 43.99, 'Baguette, pernil, catupiry, salada e molhos à sua escolha.'),
  ('Monte seu Subhero',           'Monte seu Subhero', null, 24.99, 34.99, 'Pão: francês, integral ou parmesão. Carne: hambúrguer de fraldinha, steak, frango, peito de peru ou pernil. Queijo (1 incluso): prato, cheddar, catupiry, creamcheese, mussarela ou requeijão. Escreva suas escolhas na observação.'),
  ('Monte seu Subhero com bacon', 'Monte seu Subhero', null, 30.99, 49.99, 'Pão: francês, integral ou parmesão. Carne: hambúrguer de fraldinha, steak, frango, peito de peru ou pernil. Queijo (1 incluso): prato, cheddar, catupiry, creamcheese, mussarela ou requeijão. Escreva suas escolhas na observação.'),
  ('Bacon',           'Adicionais', null, 6, 10, ''),
  ('Ovo',             'Adicionais', null, 2, 4, ''),
  ('Presunto',        'Adicionais', null, 4, 7, ''),
  ('Cebola na chapa', 'Adicionais', null, 2, 4, ''),
  ('Queijo prato',    'Adicionais', null, 5, 10, ''),
  ('Cheddar',         'Adicionais', null, 5, 10, ''),
  ('Mussarela',       'Adicionais', null, 5, 10, ''),
  ('Catupiry',        'Adicionais', null, 5, 10, ''),
  ('Creamcheese',     'Adicionais', null, 5, 10, ''),
  ('Requeijão',       'Adicionais', null, 5, 10, ''),
  ('Barbecue',        'Molhos', null, 1.5, 3, ''),
  ('Ketchup',         'Molhos', null, 1, 2, ''),
  ('Maionese',        'Molhos', null, 1, 2, ''),
  ('Maionese grill',  'Molhos', null, 1.5, 3, ''),
  ('Mostarda e mel',  'Molhos', null, 1.5, 3, ''),
  ('Molho do chefe',  'Molhos', null, 3, 5, ''),
  ('Alface',                'Saladas', null, 1.5, 3, ''),
  ('Tomate',                'Saladas', null, 1, 2, ''),
  ('Cebola roxa',           'Saladas', null, 1, 2, ''),
  ('Picles',                'Saladas', null, 3, 5, ''),
  ('Cebola caramelizada',   'Saladas', null, 4, 7, ''),
  ('Cogumelo caramelizado', 'Saladas', null, 5, 8, ''),
  ('Batata frita',             'Batata', 7, null, null, ''),
  ('Molho do chefe p/ batata', 'Batata', 5, null, null, ''),
  ('Coca-Cola Lata',      'Bebidas', 5, null, null, ''),
  ('Coca-Cola Lata Zero', 'Bebidas', 5, null, null, ''),
  ('Guaraná Lata',        'Bebidas', 5, null, null, ''),
  ('Coca-Cola 2,5L',      'Bebidas', 15, null, null, ''),
  ('Guaraná 2L',          'Bebidas', 14, null, null, '');
