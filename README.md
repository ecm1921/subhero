# Subhero · Baguette & Burguer

Sistema de pedidos **gratuito e de código aberto** para a Subhero, uma lanchonete de bairro. O cliente pede pelo celular, sem pagar comissão para aplicativo de delivery, a equipe atende em qualquer aparelho e tudo se atualiza em tempo real.

**App:** https://ecm1921.github.io/subhero/

Este projeto reaproveita o sistema feito antes para a pastelaria [Sabor de Pastel](https://github.com/ecm1921/sabor-de-pastel). A ideia é que **qualquer pequeno negócio do bairro** possa usar este código de graça (veja "Usar no seu negócio", abaixo).

## O que o app faz

**Cliente (sem login)**
- Vê o cardápio da casa: baguettes em **15cm ou 30cm**, "Monte seu Subhero", adicionais, molhos, saladas, batata e bebidas.
- No "Monte seu Subhero", escolhe o tamanho, soma adicionais, molhos e saladas, e escreve pão, carne e queijo na observação.
- Escolhe Retirada ou Entrega e a forma de pagamento (Dinheiro com troco calculado, Pix, Débito ou Crédito).
- Envia o pedido e acompanha o andamento em tempo real: Recebido → Preparando → Pronto (ou "Saiu para entrega") → Entregue.
- Pode mandar o pedido completo para o WhatsApp da loja com um toque.

**Equipe (usuário e senha)**
- Fila de pedidos do dia com aviso sonoro quando chega pedido novo.
- Aceitar, marcar como pronto ou saiu para entrega, entregar e cancelar.
- "Avisar no WhatsApp": abre a mensagem pronta para o cliente.
- Impressão de comanda em impressora térmica de 80 mm.
- Registro de pedidos feitos no balcão.
- Resumo do dia: total, ticket médio, vendas por forma de pagamento, mais vendidos e exportação em CSV.

**Admin**
- Tudo da equipe, mais o cardápio (criar, editar preços, marcar esgotado, excluir) e o **log de ações**, que mostra quem fez o quê e quando.

## Usar no seu negócio

O sistema não tem custo: GitHub Pages e o plano grátis do Supabase bastam para uma loja pequena.

1. Faça um **fork** deste repositório no GitHub.
2. Troque o nome e o logo da loja (`src/assets/fotos/logo-subhero.png`, textos "Subhero" e `index.html`) e as cores no começo de `src/styles/tema.css`.
3. Troque o cardápio em `supabase/seed.sql` (e, se as categorias forem outras, em `src/domain/tipos.ts` e `supabase/migrations/0001_schema.sql`).
4. Crie o banco e as contas seguindo [docs/configurar-supabase.md](docs/configurar-supabase.md).
5. Em **Settings → Secrets and variables → Actions**, cadastre `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY` e `VITE_WHATSAPP_LOJA`; em **Settings → Pages**, escolha **GitHub Actions**. A cada push na `main` o site é publicado.

## Tecnologias

- **React 18 + TypeScript + Vite**, publicado no **GitHub Pages** por GitHub Actions.
- **Supabase**: PostgreSQL, autenticação e atualização em tempo real.
- **Vitest + Testing Library** para os testes da interface e das regras.
- **PGlite** (PostgreSQL rodando dentro do Node) para testar o SQL sem depender de servidor.

## Como a segurança funciona

O app usa só a chave pública do Supabase. Quem decide o que cada pessoa pode fazer é o **banco de dados**, com Row Level Security (RLS) e funções SQL. Assim, mesmo quem tentar acessar a API direto não passa das regras.

| Quem | Cardápio | Pedidos | Log |
|---|---|---|---|
| Cliente (sem login) | vê só itens disponíveis | cria pedido; vê só o próprio, pelo código aleatório do pedido | não vê |
| Balconista | vê tudo | vê e muda o status | não vê |
| Admin | vê e altera | vê, muda o status e cancela | vê |

Regras que ficam no banco, e não na tela:

- **Preço e total** são calculados pelo banco no momento do pedido. O valor enviado pelo aparelho é ignorado.
- **Número do pedido** recomeça todo dia e nunca se repete, mesmo com dois pedidos ao mesmo tempo.
- **Status** só avança nas transições permitidas. Não dá para voltar nem "pular" etapas.
- **Log** é gravado por triggers, então nenhuma alteração passa sem registro.
- **Login por usuário**: um usuário inexistente recebe a mesma resposta de senha errada, para não revelar quem tem conta.

## Testes

```bash
npm test          # interface e regras (Vitest)
npm run test:db   # SQL: tabelas, funções, permissões e log (PGlite)
```

Os testes SQL de `supabase/tests` também rodam no SQL Editor do Supabase. Cada arquivo roda dentro de uma transação desfeita no fim, então não deixa nada gravado.

## Rodar no computador

1. Instale o Node.js 20 ou mais novo.
2. `npm install`
3. Copie `.env.example` para `.env.local` e preencha com os dados do seu projeto Supabase.
4. `npm run dev`

Para criar o banco e as contas, siga [docs/configurar-supabase.md](docs/configurar-supabase.md).

## Organização do código

```
src/domain/       regras puras e testadas (preço, total, status, WhatsApp, resumo, log)
src/services/     acesso ao Supabase e tradução de erros para mensagens em português
src/auth/         login, sessão e proteção de rotas por papel
src/features/     telas do cliente, da equipe e do admin
src/components/   botões, chips, modal, aviso, quantidade, status
supabase/         migrations, cardápio inicial e testes SQL
```

## Contexto

Projeto de Extensão III do curso de Ciência da Computação, no Programa de Inovação e Empreendedorismo. A solução foi feita para negócios reais do bairro e publicada como código aberto para que outros pequenos empreendedores possam usar.

**Objetivo de Desenvolvimento Sustentável da ONU:** meta **8.3**, que trata de apoiar micro e pequenas empresas, o empreendedorismo e a inovação.

Autor: Eduardo Coelho de Moreira.

## Licença

[MIT](LICENSE): pode usar, copiar, modificar e distribuir à vontade, inclusive em negócios comerciais.
