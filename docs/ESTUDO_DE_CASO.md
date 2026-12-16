# GerentAll: estudo de caso técnico

> Sistema de retaguarda e frente de caixa (PDV) para mercadinhos e pequenos
> comércios. Este documento descreve o problema que o sistema resolve, as
> regras de negócio que ele protege, as decisões de arquitetura e segurança e
> como a qualidade é garantida. Para instalar e rodar, veja o
> [README](../README.md).

**Autor:** Vinicius R. Villela · **Período:** 15/11/2026 a 16/12/2026 (em desenvolvimento)
· **Licença:** Apache 2.0

---

## Sumário

1. [Resumo para quem avalia](#1-resumo-para-quem-avalia)
2. [O problema](#2-o-problema)
3. [O projeto em números](#3-o-projeto-em-números)
4. [Arquitetura](#4-arquitetura)
5. [Regras de negócio](#5-regras-de-negócio)
6. [Defesa em camadas](#6-defesa-em-camadas)
7. [Segurança e privacidade](#7-segurança-e-privacidade)
8. [Qualidade e entrega](#8-qualidade-e-entrega)
9. [Decisões e trade-offs](#9-decisões-e-trade-offs)
10. [Linha do tempo](#10-linha-do-tempo)
11. [Próximos passos](#11-próximos-passos)

---

## 1. Resumo para quem avalia

- **Produto completo, não um CRUD:** cadastros, estoque por lote e validade,
  importação de NF-e com a assinatura digital conferida, compras, contas a
  pagar, relatórios, um app de celular como coletor e a frente de caixa (PDV).
- **Stack:** ASP.NET Core (.NET 10) em camadas, EF Core, MariaDB, Flutter
  (desktop Linux/Windows e Android), Docker e GitHub Actions.
- **Regras de negócio no domínio, repetidas no banco:** o que não pode
  acontecer (estoque negativo, desconto sem autorização, sangria maior que o
  dinheiro da gaveta) é recusado pelo código de domínio e também por
  constraints e triggers do MariaDB.
- **Segurança tratada como requisito:** JWT com revogação imediata,
  limite de tentativas, menor privilégio no banco, atualização assinada com
  volta automática, celular com certificado fixado e mapeamento de dados
  pessoais (LGPD).
- **845 testes automatizados** (domínio, API e app), rodando no CI a cada push.

---

## 2. O problema

Mercadinhos de bairro costumam controlar estoque em planilha, receber
mercadoria sem conferir a nota e vender num caixa que não conversa com o
estoque. Os prejuízos típicos são:

| Dor da loja | Como o GerentAll responde |
|---|---|
| Estoque "na fé", que ninguém sabe por que mudou | O saldo é um livro-razão: soma de movimentações, cada uma com quem, quando e por quê |
| Produto vencendo na prateleira | Estoque por lote e validade; a venda sai do lote que vence primeiro; alertas e sugestão de promoção |
| Nota fiscal que não bate com o que chegou | Importação do XML, conferência caixa por caixa e devolução ao fornecedor do que faltou ou veio errado |
| Margem que some quando o fornecedor reajusta | Alerta de margem na importação da nota e comparativo de preço por fornecedor |
| Desconto dado sem controle no caixa | Desconto só com login e senha de um gerente, gravado com quem autorizou |
| Diferença de dinheiro no fechamento | Gaveta conferida: abertura, vendas em dinheiro, sangrias e suprimentos entram no valor esperado |

---

## 3. O projeto em números

| Item | Quantidade |
|---|---|
| Código C# (API, domínio, aplicação, infraestrutura) | ~15,5 mil linhas em 164 arquivos |
| Código Dart (app Flutter) | ~29,3 mil linhas |
| Testes C# + Dart | ~15 mil linhas, **845 testes** (296 de domínio, 348 de API, 201 do app) |
| Banco de dados | 31 tabelas, 15 triggers, 10 views, 84 constraints `CHECK` |
| Scripts de atualização do banco | 16, todos idempotentes (podem rodar de novo sem estragar nada) |
| Controllers da API | 17 |
| Histórico | 48 commits em um mês |

---

## 4. Arquitetura

```mermaid
flowchart LR
    subgraph Clientes
        D[App Flutter<br/>desktop]
        C[App Flutter<br/>celular coletor]
    end
    D -- HTTP localhost --> API
    C -- HTTPS na rede da loja<br/>certificado fixado --> API
    subgraph Backend[.NET 10]
        API[Mercadinho.Api<br/>controllers, autenticação, limites]
        APP[Application<br/>casos de uso]
        DOM[Domain<br/>regras, sem dependências]
        INF[Infrastructure<br/>EF Core, e-mail, backup]
    end
    API --> APP --> DOM
    APP --> INF
    INF --> DB[(MariaDB 11.4<br/>constraints, triggers, views)]
```

- **Domain** não conhece banco, HTTP nem framework. Entidades como `Venda`,
  `SessaoDeCaixa`, `Usuario` e `MovimentacaoDeEstoque` validam o próprio
  estado e recusam operações inválidas.
- **Application** orquestra os casos de uso (abrir caixa, finalizar venda,
  importar nota) e define as interfaces de repositório.
- **Infrastructure** implementa os repositórios com EF Core e os serviços
  externos (e-mail em fila, consulta de CNPJ, backup).
- **Api** só traduz HTTP: autenticação JWT, autorização por perfil, limite de
  tentativas e tratamento de erros em `ProblemDetails`.

Nos testes, os repositórios são trocados por versões em memória: a API inteira
roda em `WebApplicationFactory` sem banco e sem senhas.

---

## 5. Regras de negócio

### 5.1 Estoque como livro-razão

O saldo de um produto não é um campo editável. Ele é a soma das movimentações
(entrada por nota, venda, avaria, ajuste de inventário, devolução), cada uma
com usuário, data e motivo. Isso dá auditoria completa sem esforço extra.

- O trigger `tg_mov_valida` **trava a linha do produto** antes de conferir o
  saldo: duas vendas simultâneas não leem o mesmo saldo antigo e nenhuma saída
  deixa o estoque negativo.
- O saldo é controlado **por lote e validade**; a venda consome o lote que
  vence primeiro (FEFO, *first expired, first out*).

### 5.2 Entrada de mercadoria (NF-e)

1. O XML é importado e a **assinatura digital é conferida sem internet**: o
   XML não pode ter sido alterado, o certificado tem que ser do CNPJ do
   emitente e valer na data da nota.
2. A nota fica "a chegar" até a conferência física, caixa por caixa, que pode
   ser feita pela câmera do celular.
3. Só então entra no estoque, com lote e validade. A mesma nota nunca entra
   duas vezes.
4. Cada duplicata da nota vira uma conta a pagar; divergências viram
   devolução ao fornecedor.

### 5.3 Frente de caixa (PDV)

O PDV foi pensado para o operador trabalhar **só pelo teclado**, com leitor de
código de barras, e para que nenhuma ação sensível aconteça sem rastro.

#### Acesso ao caixa

- O PDV fica na **tela de login**, separado do gerenciamento. O operador entra
  com um **código de até 4 dígitos** (0001 a 9999), gerado em sequência pelo
  Admin no cadastro de usuários.
- O perfil Operador **não entra no gerenciamento**: o login por e-mail e senha
  o recusa, e um middleware da API devolve `403` para qualquer rota fora de
  `/api/pdv`. Mesmo quem descobrir um código não consegue ler cadastros,
  custos ou relatórios.
- Cada entrada fica no registro de acessos como `PDV 0001`.

#### Venda

- Leitura por pistola USB (que funciona como teclado), por digitação
  (`3*código` multiplica) ou pelo **celular como pistola**, em tempo real.
- O cliente é identificado por um código de 4 caracteres ou pelo CPF; o
  desconto cadastrado dele entra sozinho, e cliente bloqueado gera alerta.
- Pagamento misto (dinheiro, Pix, débito, crédito, vale) com cálculo de
  troco. Um código de barras lido por engano num campo de valor é recusado:
  ele nunca vira "valor recebido".

#### Descontos em três níveis

Os descontos são aplicados sempre na mesma ordem, e cada nível é calculado
sobre o resultado do anterior:

| Ordem | Desconto | Quem decide | Tecla |
|---|---|---|---|
| 1 | No item (R$ ou %) | Gerente ou Admin, com login e senha | F7 |
| 2 | Do cliente (% do cadastro) | Automático | ao identificar o cliente |
| 3 | Na venda toda (R$ ou %) | Gerente ou Admin, com login e senha | Ctrl+D |

**Exemplo:** 2 cafés de R$ 20,00 (R$ 40,00) com R$ 2,00 de desconto em cada
um → R$ 36,00. Cliente com 10% → R$ 32,40. Desconto de R$ 2,40 na venda → **R$ 30,00**.

Regras que protegem a loja:

- Desconto no item sempre menor que o valor do item; desconto na venda sempre
  menor que o total. A venda nunca é zerada por desconto.
- A **autorização do gerente** é um token aleatório guardado só na memória da
  API, válido por 15 minutos e aceito apenas com a venda finalizada dentro
  desse prazo. Senha errada conta para o bloqueio da conta do gerente.
- Se a compra muda depois do desconto (outro produto, outra quantidade), o
  desconto daquele nível sai e o caixa avisa: o gerente autorizou aquele
  valor para aquela compra.
- O banco grava **quem autorizou** cada desconto (`venda_item.desconto_autorizado_por`
  e `venda.desconto_autorizado_por`), e constraints recusam desconto sem autorizador.

```mermaid
sequenceDiagram
    participant O as Operador (PDV)
    participant G as Gerente
    participant A as API
    participant B as MariaDB
    O->>O: F7 no item, digita "10%"
    G->>O: login e senha
    O->>A: POST /api/pdv/autorizacao-de-desconto
    A->>A: confere senha, perfil e bloqueio
    A-->>O: token (15 min)
    O->>A: POST /api/pdv/vendas (itens, descontos, token)
    A->>A: domínio valida limites e ordem dos descontos
    A->>B: grava venda, itens e quem autorizou
    B->>B: CHECK e triggers conferem de novo
    A-->>O: venda nº, total e troco
```

#### Gaveta: sangria, suprimento e fechamento

O valor esperado na gaveta é sempre:

```
dinheiro esperado = abertura + vendas em dinheiro (já sem o troco)
                    + suprimentos − sangrias
```

- **Sangria** (Ctrl+S): retirada de dinheiro, com valor e motivo. É recusada
  se passar do que há na gaveta.
- **Suprimento** (Ctrl+U): reforço de troco, com valor e motivo; só com o
  caixa aberto.
- Sangrias e suprimentos são **imutáveis**: triggers recusam `UPDATE` e `DELETE`.
- A mesma conta existe no app, no trigger da sangria e na view
  `vw_fechamento_caixa`. O fechamento (F12) mostra a diferença entre o
  contado e o esperado.

#### Atendimento

- **Venda em espera** (Ctrl+O): estaciona até 9 vendas para atender outro
  cliente. O caixa não fecha nem sai com venda em espera.
- **Conferência para o cliente** (Ctrl+L): a compra em letra grande, com nome,
  quantidade e valor, atualizada a cada produto lido.
- **Reimpressão de cupom** (Ctrl+R): de qualquer venda, pelo número, montado
  a partir do que foi gravado (itens, descontos, pagamentos e troco). É um
  comprovante não fiscal de 40 colunas, sem acentos, compatível com
  impressoras térmicas simples.
- **Relatório do turno**: vendas e totais por forma de pagamento, exportável
  para planilha.

### 5.4 Usuários e perfis

| Perfil | Acesso | Como entra |
|---|---|---|
| Admin | Tudo, inclusive usuários, dados da loja e atualização | E-mail e senha |
| Gerente | Cadastros, notas, estoque, financeiro e relatórios; autoriza descontos | E-mail e senha |
| Operador | Só o PDV | Código de 4 dígitos |

- Trocar senha ou perfil, ou desativar alguém, **derruba na hora** os logins
  abertos daquela pessoa (carimbo de segurança conferido a cada requisição).
- A loja nunca fica sem um Admin ativo.
- Usuários não são apagados, só desativados, para o histórico continuar
  mostrando quem fez cada coisa.

---

## 6. Defesa em camadas

Cada regra importante é conferida em mais de um lugar. Se uma camada falhar,
a seguinte segura.

| Regra | App | Domínio | API | Banco |
|---|---|---|---|---|
| Estoque nunca negativo | aviso ao passar o item | `Venda.Vender` | — | trigger com trava da linha |
| Desconto exige gerente | pede login e senha | `ArgumentException` sem autorizador | token válido por 15 min | `CHECK` + FK para `usuario` |
| Desconto menor que o valor | recusa no diálogo | validação no item e na venda | — | `CHECK` de desconto |
| Sangria até o dinheiro da gaveta | mostra o saldo | `SangriaDeCaixa` | mensagem com o saldo | trigger `tg_sangria_valida` |
| Sangria e suprimento imutáveis | — | sem métodos de alteração | sem rota de alteração | triggers sem `UPDATE`/`DELETE` |
| Operador só no PDV | botão separado no login | `Usuario.NovoOperador` | middleware `403` | `CHECK` de perfil e código único |

---

## 7. Segurança e privacidade

- **Autenticação:** JWT com carimbo de segurança no token, revogação imediata,
  bloqueio de 15 minutos após 5 senhas erradas, tempo de resposta igual para
  usuário que existe ou não (hash falso) e registro de acessos por 180 dias.
- **Limite de tentativas** nas rotas de login, redefinição de senha e
  autorização de desconto.
- **Senhas** só como hash PBKDF2; o domínio nunca recebe a senha em texto.
- **Banco com menor privilégio:** a conta da API não pode apagar tabelas.
- **Atualização assinada:** o build roda num job sem acesso à chave; outro job
  assina. O programa confere assinatura e SHA-256, faz backup do banco antes e
  volta tudo sozinho se a API nova não responder em 60 segundos.
- **Celular na rede da loja** por HTTPS com o certificado fixado pelo QR code:
  ninguém no mesmo Wi-Fi consegue se passar pela API.
- **Segredos fora do Git:** user-secrets no desenvolvimento e variáveis de
  ambiente em produção.
- **LGPD:** cada dado pessoal está mapeado com finalidade e prazo de guarda
  (ver o README); e-mails aparecem mascarados nos logs; o XML da NF-e não é
  guardado, só os campos necessários.

---

## 8. Qualidade e entrega

- **Testes de domínio** (xUnit): regras puras, sem banco, rodam em menos de 1 s.
- **Testes de API** com `WebApplicationFactory` e repositórios em memória:
  cobrem permissões por perfil, fluxos completos de venda e códigos HTTP.
- **Testes de widget** no Flutter com uma API falsa: simulam o teclado do caixa
  (F7, Ctrl+D, Ctrl+L...) e conferem o que vai para a API.
- **Teste de mapeamento** confere se cada propriedade do EF Core existe como
  coluna no script do banco.
- **Validação em MariaDB real** antes de cada entrega de banco: o script novo
  roda duas vezes num banco antigo e o esquema completo é criado do zero.
- **CI no GitHub Actions** a cada push, e um workflow separado para publicar
  versões assinadas.
- **Atualizações do banco idempotentes**, com controle na tabela
  `atualizacao_banco`.

---

## 9. Decisões e trade-offs

| Decisão | Motivo | Custo assumido |
|---|---|---|
| Operador entra só com o código, sem senha | Agilidade na troca de turno, pedido do negócio | Quem souber um código abre o caixa no nome do outro; mitigado com token restrito ao PDV e registro de acessos |
| Autorização do gerente em memória, por 15 min | Não pedir a senha a cada item da mesma venda | Reiniciar a API invalida autorizações em andamento |
| Senha errada do gerente responde `400`, não `401` | O app trata `401` como sessão expirada e deslogaria o operador | Código HTTP menos "puro" |
| Venda em espera só no app | Simples e sem estado parcial no banco | Fechar o programa perde as vendas em espera (por isso ele bloqueia a saída) |
| Desconto sai quando a compra muda | O gerente autorizou um valor para uma compra específica | O operador precisa pedir de novo |
| Cupom sem acentos, 40 colunas | Funciona em qualquer impressora térmica barata | Texto menos bonito |
| Flutter no lugar do Avalonia (início do projeto) | Um código só para desktop e Android | Reescrita das primeiras telas |

---

## 10. Linha do tempo

| Período | Entregas |
|---|---|
| 15–17/11 | Fundação: camadas, MariaDB, segredos fora do repositório |
| 22–28/11 | Fornecedores (CNPJ pela BrasilAPI), categorias, app Flutter, login e e-mail, produtos, estoque, NF-e, atualização automática |
| 29/11–03/12 | Revisões de segurança e LGPD, painel e relatórios, perfis, anti-desperdício, app coletor no celular |
| 06–11/12 | Celular por HTTPS com certificado fixado, clientes, devolução, contas a pagar, pedidos de compra, backup, visual novo, dados fiscais |
| 12–13/12 | PDV: venda, cliente, pagamento, relatório do turno e leitores; licença e README bilíngue |
| 16/12 | PDV: descontos em três níveis com autorização, sangria, suprimento, venda em espera, cupom, conferência para o cliente e acesso do operador por código |

---

## 11. Próximos passos

- **NFC-e:** emissão do cupom fiscal no caixa (depende do certificado A1 da
  loja e da homologação na SEFAZ). Os dados fiscais por produto já estão prontos.
- **Fiado:** venda a prazo com contas a receber por cliente.
- **Balança:** leitura do peso direto da balança do caixa.
- **Consulta à SEFAZ:** situação da nota, download automático e manifestação.

---

*O desenvolvimento usou o Claude Code como assistente de programação; as
decisões de produto, regras de negócio e revisões foram do autor. Detalhes no
[README](../README.md#desenvolvimento-com-ia).*
