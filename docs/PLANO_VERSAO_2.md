# Plano da versão 2.0

A 1.0.0 (tag `v1.0.0`) é o GerentAll feito para o mercadinho. A 2.0 o torna um
sistema de gestão para **qualquer negócio**, de qualquer porte, e separa o PDV
em um programa próprio. A ordem é **backend primeiro, frontend por último**. A
publicação (tag `v2.0.0`) só acontece depois da confirmação do dono do projeto.

## Decisões já tomadas

| Tema | Decisão |
|---|---|
| Queda da API | O PDV troca sozinho para uma **API reserva**. Se as duas caírem, o caixa para (sem modo offline). |
| Reformulação | Produto **e** código: os projetos `Mercadinho.*` viram `GerentAll.*`. |
| Fiado | Nova forma de pagamento **Fiado** no PDV, só para cliente identificado, sem bloqueio e dentro do limite. |
| Relatório do operador | Tela no gerenciamento e cupom impresso no fechamento do caixa. |

## Fases

### Fase 1: renomeação (backend)
- `Mercadinho.Api/Application/Domain/Infrastructure` e os testes passam a `GerentAll.*`.
  A solução passa a `GerentAll.slnx`.
- Dockerfile, CI, scripts de empacotar, instalar e atualizar acompanham.
- **Instalações já existentes:** o atualizador aceita a DLL nova e a antiga e
  corrige o serviço systemd. O nome do banco (`gerentall`) não muda.

### Fase 2: GerentAll para qualquer negócio (backend)
- **Ramo do negócio** nos dados da empresa: mercado, loja, farmácia,
  restaurante, serviços, outro. O ramo define os padrões, e tudo continua editável.
- **Módulos liga/desliga:** validade e lotes, balança, NF-e de entrada,
  coletor, PDV e fiado. A API recusa as rotas de um módulo desligado.
- **Unidades configuráveis:** além de UN/KG/L, aparecem M, M², CX, PC, PAR,
  SC e HORA (serviço). O que permite fração continua sendo uma regra da unidade.
- **Produto ou serviço:** um serviço não tem estoque e vende sem baixa.
- Textos genéricos na API ("loja/mercadinho" vira "empresa").

### Fase 3: contas a receber e fiado (sugestão 1)
- Tabela `conta_a_receber`: cliente, origem (venda fiado ou lançamento manual),
  valor, vencimento e situação (aberta, paga em parte, paga, cancelada).
  Os recebimentos ficam guardados como histórico.
- Cliente ganha **limite de crédito** e **dias de prazo**. Quem tem conta
  vencida há mais de N dias (configurável) é bloqueado para fiado.
- PDV: a forma **Fiado** gera a conta a receber, na mesma transação da venda.
- Recebimento: baixa total ou parcial, com a forma em que entrou. O dinheiro
  recebido no caixa conta no saldo da gaveta.

### Fase 4: fluxo de caixa e resultado (sugestão 2)
- **Fluxo de caixa:** entradas (vendas e recebimentos) e saídas (contas pagas),
  com saldo realizado e projetado em 30, 60 e 90 dias.
- **Resultado (DRE simples):** receita, descontos, custo das mercadorias,
  lucro bruto e despesas pagas.
- **Por operador e caixa:** dia, semana e mês. Inclui vendas por forma de
  pagamento, descontos dados, cancelamentos, sangrias, suprimentos, fiado
  concedido e diferença de caixa.
- **Relatório de fechamento do caixa:** gerado ao fechar e guardado para
  reimpressão (`GET /api/pdv/caixas/{id}/relatorio`).

### Fase 5: auditoria (sugestão 9)
- `GET /api/auditoria`: uma linha do tempo única com alterações de preço,
  ajustes de estoque, descontos autorizados, usuários, acessos, sangrias e
  cancelamentos. Filtros por pessoa, tipo e período. Só para Admin.
- Usa os registros que já existem: livro-razão, histórico de preço,
  `log_acesso` e vendas. Onde faltar registro, entra uma tabela `auditoria`
  alimentada pelos serviços.

### Fase 6: PDV como programa separado (backend)
- `GET /api/pdv/configuracao`: identificação do caixa, versão mínima do PDV e
  módulos ligados.
- **API reserva:** um segundo endereço com o mesmo banco (réplica ou outro
  servidor). O PDV testa a principal (`/api/saude`), troca para a reserva se
  ela falhar e volta quando a principal responder.
- **Backup de segurança:** antes de trocar, e de hora em hora, a API faz o
  backup do banco. Quando a principal volta, um **conferidor** compara as
  vendas e movimentações feitas pela reserva com o banco principal, completa
  o que faltar e mostra as divergências para o Admin decidir. Nada é
  sobrescrito em silêncio.
- **Atualização do PDV:** o manifesto assinado passa a ter um pacote `pdv`
  separado do `app`.

### Fase 7: frontend
- **Gerenciamento:** telas de contas a receber, fluxo de caixa, resultado,
  relatório por operador, auditoria, ramo e módulos, e unidades.
- **PDV separado:** um segundo alvo do Flutter (`lib/main_pdv.dart`) com
  instalador próprio e atalho "GerentAll PDV". Tem um menu de configuração
  simples: versão, procurar atualização, API principal, API reserva e teste de
  conexão.
- **Fiado** e **impressão do relatório de fechamento** no caixa.

### Fase 8: documentação e publicação
- README, estudo de caso e o `CHANGELOG` da 2.0.
- Depois da confirmação: tag `v2.0.0`.
