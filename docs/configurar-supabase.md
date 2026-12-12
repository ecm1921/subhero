# Configurar o Supabase e a publicação

Passo a passo para colocar o app no ar. Leva uns 20 minutos e é feito uma única vez.

## 1. Criar o projeto

1. Entre em https://supabase.com e crie uma conta (pode ser com o e-mail da loja).
2. Crie o projeto **subhero**, na região **South America (São Paulo)**. Guarde a senha do banco.
3. Opcional: crie também um projeto **subhero-teste** para testar mudanças antes de mexer no da loja.

## 2. Criar o banco

No projeto, abra **SQL Editor → New query**, cole **todo** o conteúdo de `supabase/INSTALAR_tudo.sql` e clique em **Run**. Ele cria as tabelas, as regras de segurança e o cardápio inicial.

(Se preferir rodar por partes, os mesmos arquivos estão em `supabase/migrations/`, na ordem dos números, e depois `supabase/seed.sql`.)

Depois, só no projeto de **teste**, rode os arquivos de `supabase/tests/` (o `01`, o `02`, o `03` e o `04`). O resultado de cada um tem que ser `OK`. Não rode a pasta `supabase/tests/_local`, que é só para o computador.

## 3. Conferir o tempo real

Abra **Database → Publications** e confira se a tabela `pedidos` está marcada em `supabase_realtime`. Se não estiver, marque.

## 4. Criar as contas da equipe

Primeiro, desligue o cadastro público: em **Authentication → Sign In / Providers**, desligue **Allow new users to sign up** e clique em **Save**. Assim só você cria contas. O botão **Add user** continua funcionando.

Para cada pessoa (admin e cada balconista):

1. Abra **Authentication → Users → Add user → Create new user**.
2. Informe o **e-mail** da pessoa e uma **senha** (pelo menos 8 caracteres). Marque **Auto Confirm User**.
3. Copie o **UID** do usuário criado.
4. No **SQL Editor**, rode trocando os valores:

```sql
insert into perfis (id, usuario, nome, papel)
values ('COLE-O-UID-AQUI', 'joao.subhero', 'João', 'balconista');
```

- `usuario`: o que a pessoa digita no login. O padrão da loja é **primeironome.subhero**, sem acento nem ç (`joao`, não `joão`). O primeiro nome pode ter até 16 letras, porque o usuário inteiro tem no máximo 30 caracteres.
- `papel`: `admin` ou `balconista`.

Para tirar o acesso de alguém: `update perfis set ativo = false where usuario = 'joao.subhero';`

**Link de recuperação de senha:**

1. Em **Authentication → URL Configuration**, coloque `https://ecm1921.github.io/subhero/` em **Site URL** e em **Redirect URLs**.
2. O modelo de e-mail padrão do Supabase já funciona, desde que a pessoa abra o link **no mesmo aparelho e navegador** em que clicou em "Esqueci minha senha".
3. Opcional: para o link funcionar em qualquer aparelho, configure um SMTP próprio em **Authentication → Emails**. Sem SMTP o Supabase não deixa editar o modelo. Depois, troque o link do modelo **Reset Password** por:

```html
<a href="{{ .SiteURL }}?token_hash={{ .TokenHash }}&type=recovery">Criar nova senha</a>
```

**Plano B: o admin troca a senha de alguém.** No **SQL Editor**, troque o usuário e a senha e rode:

```sql
update auth.users set encrypted_password = crypt('NOVA-SENHA-AQUI', gen_salt('bf'))
where id = (select id from perfis where usuario = 'joao.subhero');
```

## 5. Ligar o app ao Supabase

Em **Project Settings → API**, copie a **Project URL** e a chave **anon public**. Nunca use a chave `service_role` no app.

- **No computador (projeto de teste):** crie o arquivo `.env.local` com base no `.env.example`.
- **No GitHub (projeto de produção):** no repositório, abra **Settings → Secrets and variables → Actions → New repository secret** e crie:
  - `VITE_SUPABASE_URL`
  - `VITE_SUPABASE_ANON_KEY`
  - `VITE_WHATSAPP_LOJA` = `5531975423850`

## 6. Ativar o GitHub Pages

No repositório, abra **Settings → Pages → Build and deployment → Source** e escolha **GitHub Actions**. A cada envio para a branch `main`, o app é testado e publicado sozinho.

## 7. Manter o projeto ativo

No plano gratuito, o Supabase pausa projetos sem uso por cerca de uma semana. Use o app ou abra o painel pelo menos uma vez por semana.
