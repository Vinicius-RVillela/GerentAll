# GerentAll: estudo de caso técnico

> **Gestão prática para pequenos negócios, em código aberto.** O GerentAll é
> um sistema de retaguarda e frente de caixa (PDV) para qualquer comércio que
> precise controlar estoque, compras, financeiro e vendas sem planilhas e sem
> pagar licença. O mercadinho foi escolhido como **implementação de
> referência** por ser um dos casos mais exigentes do varejo. Se funciona
> nele, a base atende negócios mais simples com pouca ou nenhuma adaptação.

**Criador:** Vinícius Ribeiro Villela ([@Vinicius-RVillela](https://github.com/Vinicius-RVillela))
· **Licença:** [Apache 2.0](../LICENSE) · **Período:** 15/11/2026 a 16/12/2026 (em desenvolvimento)

Para instalar e rodar, veja o [README](../README.md).

---

## Sumário

1. [Resumo](#1-resumo)
2. [Para quem é](#2-para-quem-é)
3. [As dores que o GerentAll resolve](#3-as-dores-que-o-gerentall-resolve)
4. [Por que o mercadinho como referência](#4-por-que-o-mercadinho-como-referência)
5. [Módulos e o quanto cada um é genérico](#5-módulos-e-o-quanto-cada-um-é-genérico)
6. [O projeto em números](#6-o-projeto-em-números)
7. [Arquitetura](#7-arquitetura)
8. [Regras de negócio](#8-regras-de-negócio)
9. [Defesa em camadas](#9-defesa-em-camadas)
10. [Segurança e privacidade](#10-segurança-e-privacidade)
11. [Qualidade e entrega](#11-qualidade-e-entrega)
12. [Decisões e trade-offs](#12-decisões-e-trade-offs)
13. [Código aberto: use, modifique e mencione o criador](#13-código-aberto-use-modifique-e-mencione-o-criador)
14. [Linha do tempo](#14-linha-do-tempo)
15. [Próximos passos](#15-próximos-passos)

---

## 1. Resumo

- **Um sistema de gestão completo para o pequeno negócio:** cadastros,
  estoque, entrada de nota fiscal (NF-e), compras, contas a pagar, relatórios,
  frente de caixa e um app de celular que funciona como coletor.
- **Pensado para quem não tem equipe de TI:** roda num computador da loja
  (Linux ou Windows), com backup automático e atualização por um botão que
  volta sozinha se algo der errado.
- **Código aberto (Apache 2.0):** qualquer pessoa ou empresa pode usar,
  adaptar ao próprio negócio e até vender serviços em cima, desde que mantenha
  o crédito ao criador.
- **Engenharia de produção:** .NET 10 em camadas, Flutter (desktop e
  Android), MariaDB com regras repetidas em constraints e triggers, JWT com
  revogação imediata, atualização assinada e **845 testes automatizados** no
  CI.

---

## 2. Para quem é

Qualquer negócio que **compra, guarda e vende mercadoria** e precisa de
controle sem burocracia. A tabela mostra o encaixe esperado em cada ramo:

| Tipo de negócio | O que já serve como está | O que pede ajuste |
|---|---|---|
| Mercadinho, mercearia, conveniência | Tudo (é a implementação de referência) | Emissão da NFC-e (em andamento) |
| Padaria, açougue, hortifrúti | Estoque por lote e validade, venda por peso (KG), PDV | Leitura direta da balança |
| Loja de materiais de construção | Estoque, compras por nota, PDV, contas a pagar | Unidades e embalagens específicas (metro, saco) |
| Pet shop, agropecuária | Estoque com validade (ração, medicamento veterinário), clientes com desconto | Serviços (banho, consulta) não são itens de estoque |
| Papelaria, bazar, loja de variedades | Cadastros, estoque, PDV, relatórios de curva ABC | Nada essencial |
| Distribuidora pequena | NF-e de entrada, pedidos de compra, contas a pagar, coletor no celular | Venda a prazo (fiado/contas a receber, planejado) |

O que **não** é objetivo hoje: negócios só de serviço (sem estoque), comandas
de restaurante e operações com várias filiais.

---

## 3. As dores que o GerentAll resolve

| Dor do pequeno negócio | Como o GerentAll resolve |
|---|---|
| Estoque "na fé", ninguém sabe por que mudou | O saldo é um livro-razão: soma de movimentações, cada uma com quem, quando e por quê |
| Mercadoria vencendo na prateleira | Estoque por lote e validade, venda que sai do lote que vence primeiro, alertas e sugestão de promoção |
| Nota fiscal que não bate com o que chegou | Importação do XML, conferência caixa por caixa (inclusive pela câmera do celular) e devolução ao fornecedor do que faltou |
| Margem que some quando o fornecedor reajusta | Alerta de margem ao importar a nota e comparativo de preço entre fornecedores |
| Compra no "achismo" | Projeção de compras por média móvel, curva ABC e pedidos de compra conferidos contra a nota |
| Conta esquecida e multa | Contas a pagar criadas a partir das duplicatas da nota, com vencimentos |
| Desconto dado sem controle no caixa | Desconto só com login e senha de um gerente, gravado com quem autorizou |
| Diferença de dinheiro no fechamento | Gaveta conferida: abertura, vendas em dinheiro, sangrias e suprimentos entram no valor esperado |
| Funcionário vendo custo e margem | Perfis de acesso: o operador do caixa não entra no gerenciamento |
| Perder tudo quando o computador estraga | Backup automático do banco, verificação e restauração com volta automática |
| Sistema que para quando a internet cai | Roda no computador da loja: a internet só é usada para consultar CNPJ, enviar e-mail e atualizar |
| Mensalidade de software | Código aberto, sem licença por máquina nem por usuário |
| Dados de clientes expostos | Mapeamento de dados pessoais (LGPD), CPF opcional, e-mails mascarados nos logs |

---

## 4. Por que o mercadinho como referência

O mercadinho reúne, num negócio pequeno, quase todas as dificuldades do varejo:

- **Validade:** perecíveis exigem controle por lote, ou o prejuízo vai para o lixo.
- **Peso:** frios, carnes e hortifrúti são vendidos por quilo.
- **Volume no caixa:** muitas vendas pequenas, com leitor de código de barras
  e fila. O caixa precisa ser rápido e funcionar só pelo teclado.
- **Nota fiscal:** muitos fornecedores, muitas notas por semana.
- **Margem apertada:** cada centavo de desconto ou de perda pesa.

Construir para esse cenário obrigou o sistema a ter regras sólidas de estoque,
de caixa e de autorização. Negócios com menos exigências (sem validade, sem
peso, com menos vendas) usam um subconjunto do que já existe.

---

## 5. Módulos e o quanto cada um é genérico

| Módulo | O que faz | Serve para qualquer comércio? |
|---|---|---|
| Cadastros | Fornecedores (CNPJ pela BrasilAPI), categorias e produtos com EAN, unidades e histórico | Sim |
| Clientes | Código para o caixa, desconto, bloqueio financeiro, CPF opcional | Sim |
| Estoque | Livro-razão por lote e validade, alertas, inventário | Sim (lote sem validade é tratado como não perecível) |
| NF-e por XML | Assinatura digital conferida, conferência do recebimento | Sim, para quem compra com nota |
| Compras e financeiro | Pedidos de compra, contas a pagar, devolução ao fornecedor | Sim |
| Painel e relatórios | Vendas, curva ABC, margens, projeção de compras, perdas | Sim |
| PDV | Frente de caixa com leitor, descontos autorizados, gaveta, cupom | Sim, para venda no balcão |
| Celular coletor | Conferência de nota, inventário e leitura para o caixa pela câmera | Sim |
| Dados fiscais | NCM, CEST, ICMS e PIS/Cofins por produto, para a NFC-e | Sim, no Brasil |
| Usuários e perfis | Admin, Gerente e Operador, com revogação imediata | Sim |
| Banco, instalação e atualização | Backup, restauração, instalador e atualização assinada | Sim |
| Aparência | Tema, cor, fonte e tamanho da letra por usuário | Sim |

---

## 6. O projeto em números

| Item | Quantidade |
|---|---|
| Código C# (API, domínio, aplicação, infraestrutura) | ~15,5 mil linhas em 164 arquivos |
| Código Dart (app Flutter) | ~29,3 mil linhas |
| Testes | ~15 mil linhas, **845 testes** (296 de domínio, 348 de API, 201 do app) |
| Banco de dados | 31 tabelas, 15 triggers, 10 views, 84 constraints `CHECK` |
| Scripts de atualização do banco | 16, todos idempotentes (podem rodar de novo sem estragar nada) |
| Controllers da API | 17 |
| Histórico | ~50 commits em um mês |

---

## 7. Arquitetura

```mermaid
flowchart LR
    subgraph Clientes
        D[App Flutter<br/>desktop]
        C[App Flutter<br/>celular coletor]
    end
    D -- HTTP localhost --> API
    C -- HTTPS na rede da loja<br/>certificado fixado --> API
    subgraph Backend[.NET 10]
        API[GerentAll.Api<br/>controllers, autenticação, limites]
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
  tentativas e erros em `ProblemDetails`.

**Por que isso importa para quem vai adaptar:** um ramo novo mexe sobretudo no
domínio e na aplicação. Trocar o banco, a interface ou um serviço externo não
afeta as regras de negócio. Nos testes, os repositórios são trocados por versões
em memória, e a API inteira roda sem banco e sem senhas.

No código, os projetos se chamam `Mercadinho.*` porque nasceram do domínio de
referência; o produto se chama GerentAll.

---

## 8. Regras de negócio

As regras abaixo foram escritas para o mercadinho, mas valem para qualquer
comércio de balcão.

### 8.1 Estoque como livro-razão

O saldo de um produto não é um campo editável. Ele é a soma das movimentações
(entrada por nota, venda, avaria, ajuste de inventário, devolução), cada uma
com usuário, data e motivo. Isso dá auditoria completa sem esforço extra.

- O trigger `tg_mov_valida` **trava a linha do produto** antes de conferir o
  saldo: duas vendas simultâneas não leem o mesmo saldo antigo, e nenhuma
  saída deixa o estoque negativo.
- O saldo é controlado **por lote e validade**; a venda consome o lote que
  vence primeiro (FEFO, *first expired, first out*).

### 8.2 Entrada de mercadoria (NF-e)

1. O XML é importado e a **assinatura digital é conferida sem internet**: o
   XML não pode ter sido alterado, e o certificado tem que ser do CNPJ do
   emitente e valer na data da nota.
2. A nota fica "a chegar" até a conferência física, caixa por caixa, que pode
   ser feita pela câmera do celular.
3. Só então entra no estoque, com lote e validade. A mesma nota nunca entra
   duas vezes.
4. Cada duplicata da nota vira uma conta a pagar; divergências viram
   devolução ao fornecedor.

### 8.3 Frente de caixa (PDV)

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

Regras que protegem o negócio:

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
                    + fiado recebido em dinheiro + suprimentos − sangrias
```

- **Sangria** (Ctrl+S): retirada de dinheiro, com valor e motivo. É recusada
  se passar do que há na gaveta.
- A **devolução de cliente em dinheiro** (feita na gestão) entra como sangria
  ligada à devolução: não se lança outra.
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

### 8.4 Usuários e perfis

| Perfil | Acesso | Como entra |
|---|---|---|
| Admin | Tudo, inclusive usuários, dados da empresa e atualização | E-mail e senha |
| Gerente | Cadastros, notas, estoque, financeiro e relatórios; autoriza descontos | E-mail e senha |
| Operador | Só o PDV | Código de 4 dígitos |

- Trocar senha ou perfil, ou desativar alguém, **derruba na hora** os logins
  abertos daquela pessoa (carimbo de segurança conferido a cada requisição).
- O sistema nunca fica sem um Admin ativo.
- Usuários não são apagados, só desativados, para o histórico continuar
  mostrando quem fez cada coisa.

---

## 9. Defesa em camadas

Cada regra importante é conferida em mais de um lugar. Se uma camada falhar,
a seguinte segura.

| Regra | App | Domínio | API | Banco |
|---|---|---|---|---|
| Estoque nunca negativo | avisa ao passar o item | `Venda.Vender` | — | trigger com trava da linha |
| Desconto exige gerente | pede login e senha | recusa sem autorizador | token válido por 15 min | `CHECK` + FK para `usuario` |
| Desconto não zera a venda | recusa no diálogo | validação no item e na venda | — | `CHECK` de desconto |
| Sangria até o dinheiro da gaveta | mostra o saldo | `SangriaDeCaixa` | mensagem com o saldo | trigger `tg_sangria_valida` |
| Sangria e suprimento imutáveis | — | sem métodos de alteração | sem rota de alteração | triggers sem `UPDATE`/`DELETE` |
| Operador só no PDV | botão separado no login | `Usuario.NovoOperador` | middleware `403` | `CHECK` de perfil e código único |

---

## 10. Segurança e privacidade

- **Autenticação:** JWT com carimbo de segurança no token e revogação
  imediata; bloqueio de 15 minutos após 5 senhas erradas; mesmo tempo de
  resposta para usuário que existe ou não; registro de acessos por 180 dias.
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
  (ver o [README](../README.md#privacidade-lgpd)); e-mails aparecem mascarados
  nos logs; o XML da NF-e não é guardado, só os campos necessários.

---

## 11. Qualidade e entrega

- **Testes de domínio** (xUnit): regras puras, sem banco, rodam em menos de 1 s.
- **Testes de API** com `WebApplicationFactory` e repositórios em memória:
  cobrem permissões por perfil, fluxos completos de venda e códigos HTTP.
- **Testes de widget** no Flutter com uma API falsa: simulam o teclado do caixa
  (F7, Ctrl+D, Ctrl+L...) e conferem o que vai para a API.
- **Teste de mapeamento:** confere se cada propriedade do EF Core existe como
  coluna no script do banco.
- **Validação em MariaDB real** antes de cada entrega de banco: o script novo
  roda duas vezes num banco antigo, e o esquema completo é criado do zero.
- **CI no GitHub Actions** a cada push, e um workflow separado para publicar
  versões assinadas.
- **Atualizações do banco idempotentes**, controladas pela tabela `atualizacao_banco`.

---

## 12. Decisões e trade-offs

| Decisão | Motivo | Custo assumido |
|---|---|---|
| Roda no computador da loja, não na nuvem | Funciona sem internet e sem mensalidade | Backup e atualização ficam na máquina (por isso são automáticos) |
| Operador entra só com o código, sem senha | Agilidade na troca de turno, pedido do negócio | Quem souber um código abre o caixa no nome do outro; mitigado com token restrito ao PDV e registro de acessos |
| Autorização do gerente em memória, por 15 min | Não pedir a senha a cada item da mesma venda | Reiniciar a API invalida autorizações em andamento |
| Senha errada do gerente responde `400`, não `401` | O app trata `401` como sessão expirada e deslogaria o operador | Código HTTP menos "puro" |
| Venda em espera só no app | Simples e sem estado parcial no banco | Fechar o programa perde as vendas em espera (por isso ele bloqueia a saída) |
| Desconto sai quando a compra muda | O gerente autorizou um valor para uma compra específica | O operador precisa pedir de novo |
| Cupom sem acentos, 40 colunas | Funciona em qualquer impressora térmica barata | Texto menos bonito |
| Flutter no lugar do Avalonia (início do projeto) | Um código só para desktop e Android | Reescrita das primeiras telas |

---

## 13. Código aberto: use, modifique e mencione o criador

O GerentAll é distribuído sob a **[Licença Apache 2.0](../LICENSE)**. Em
linguagem simples (o texto da licença é o que vale):

**Você pode:**

- usar o GerentAll no seu negócio, sem pagar nada;
- modificar o código para o seu ramo (padaria, loja, distribuidora...);
- redistribuir, com ou sem modificações;
- usar comercialmente, inclusive prestando serviço de instalação,
  personalização ou suporte para outras empresas.

**Você deve:**

- manter uma cópia da licença junto com o software;
- manter o arquivo **[NOTICE](../NOTICE)**, com o nome do criador,
  **Vinícius Ribeiro Villela**, em qualquer redistribuição, modificada ou não
  (seção 4(d) da licença);
- deixar claro, nos arquivos que você alterou, que eles foram modificados;
- manter os avisos de direitos autorais existentes no código.

**A licença não dá:**

- direito de usar o nome "GerentAll" como marca do seu produto (seção 6);
- garantia: o software é fornecido "como está" (seções 7 e 8).

Contribuições são bem-vindas: abra uma *issue* ou um *pull request* no
[repositório](https://github.com/Vinicius-RVillela/GerentAll).

---

## 14. Linha do tempo

| Período | Entregas |
|---|---|
| 15–17/11 | Fundação: camadas, MariaDB, segredos fora do repositório |
| 22–28/11 | Fornecedores (CNPJ pela BrasilAPI), categorias, app Flutter, login e e-mail, produtos, estoque, NF-e, atualização automática |
| 29/11–03/12 | Revisões de segurança e LGPD, painel e relatórios, perfis, anti-desperdício, app coletor no celular |
| 06–11/12 | Celular por HTTPS com certificado fixado, clientes, devolução, contas a pagar, pedidos de compra, backup, visual novo, dados fiscais |
| 12–13/12 | PDV: venda, cliente, pagamento, relatório do turno e leitores; licença Apache 2.0 e README bilíngue |
| 16/12 | PDV: descontos em três níveis com autorização, sangria, suprimento, venda em espera, cupom, conferência para o cliente e acesso do operador por código |
| 17/12 | Versão 2.0: GerentAll PDV como programa próprio, API reserva (mesmo banco e banco próprio) com conferência, ramo e módulos, DRE, fluxo de caixa, auditoria com cadeia de hash, instalação da reserva e do caixa |

---

## 15. Próximos passos

**Já entregue na 2.0 (era desta lista):** itens de serviço (cadastro de produto
ou serviço), nome do produto configurável (ramo e módulos) e o caixa em programa
separado, com API reserva. O fiado ficou para a 2.5.

**Para o mercadinho (referência):**

- **NFC-e:** emissão do cupom fiscal no caixa (depende do certificado A1 da
  loja e da homologação na SEFAZ). Os dados fiscais por produto já estão prontos.
- **Balança:** leitura do peso direto da balança do caixa.
- **Consulta à SEFAZ:** situação da nota, download automático e manifestação.

**Para ampliar o uso em outros negócios:**

- **Fiado e contas a receber:** venda a prazo por cliente, útil para
  distribuidoras, lojas de materiais e comércio de bairro.

---

*O desenvolvimento usou o Claude Code como assistente de programação; as
decisões de produto, regras de negócio e revisões foram do criador. Detalhes no
[README](../README.md#desenvolvimento-com-ia).*
