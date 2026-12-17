# GerentAll 2.0: plano técnico e de negócio

> **Situação:** em construção na branch `feat/versao-2`. A versão estável é a
> [1.0.0](https://github.com/Vinicius-RVillela/GerentAll/releases/tag/v1.0.0).
> A 2.0 só será publicada (tag `v2.0.0`) depois da confirmação do autor.
> Ordem de trabalho: **backend primeiro, frontend por último**.

## Sumário

1. [Objetivo](#1-objetivo)
2. [O que muda da 1.0 para a 2.0](#2-o-que-muda-da-10-para-a-20)
3. [Decisões tomadas](#3-decisões-tomadas)
4. [Fase 1: renomeação](#4-fase-1-renomeação-feita)
5. [Fase 2: GerentAll para qualquer negócio](#5-fase-2-gerentall-para-qualquer-negócio-feita)
6. [Fase 3: contas a receber e fiado (vai para a 2.5)](#6-fase-3-contas-a-receber-e-fiado-vai-para-a-25)
7. [Fase 4: fluxo de caixa, resultado e relatório do operador (feita)](#7-fase-4-fluxo-de-caixa-resultado-e-relatório-do-operador-feita)
8. [Fase 5: auditoria (feita)](#8-fase-5-auditoria-feita)
9. [Fase 6: PDV como programa separado, API reserva e conferência (6a e 6b feitas)](#9-fase-6-pdv-como-programa-separado-api-reserva-e-conferência-6a-e-6b-feitas)
10. [Fase 7: frontend](#10-fase-7-frontend)
11. [Fase 8: migração, documentação e publicação](#11-fase-8-migração-documentação-e-publicação)
    - [11.1 Distribuição para Linux (feita)](#111-distribuição-para-linux-feita)
12. [Fora do escopo da 2.0](#12-fora-do-escopo-da-20)
13. [Riscos](#13-riscos)

---

## 1. Objetivo

A 1.0 nasceu dentro de um mercadinho. Ela resolve bem estoque com validade,
nota de entrada e caixa, mas as telas, os textos e algumas regras partem do
pressuposto de que todo item é perecível e pesável.

A 2.0 tem três metas:

1. **Servir a qualquer negócio:** loja de roupas, material de construção,
   farmácia, lanchonete, prestador de serviço ou distribuidora. Cada um liga
   só o que usa, sem perder as regras que protegem os dados.
2. **Fechar o ciclo financeiro:** a 1.0 sabe o que a empresa deve pagar. A 2.0
   também sabe quanto ela realmente ganhou no mês, por caixa e por operador.
   O que ela tem a receber (fiado) chega na **2.5** (seção 6).
3. **Separar o caixa do escritório:** o PDV passa a ser um programa próprio,
   instalado só nos computadores de caixa. Ele continua vendendo quando a API
   principal cai, porque troca para uma API reserva.

---

## 2. O que muda da 1.0 para a 2.0

| Área | 1.0.0 | 2.0 |
|---|---|---|
| Público | Mercadinho | Qualquer negócio, com o ramo escolhido na instalação |
| Itens | Só produto, com estoque | Produto (com estoque) ou serviço (sem estoque) |
| Unidades | UN, KG, CX, L, FD fixas | Unidades do sistema mais as criadas pela empresa, com casas decimais próprias |
| Validade e lote | Sempre ligados | Módulo que liga e desliga, conforme o ramo |
| Balança, NF-e de entrada, coletor | Sempre visíveis | Módulos que ligam e desligam |
| Formas de pagamento no PDV | Dinheiro, Pix, Débito, Crédito, Vale | As mesmas. O **Fiado** chega na 2.5 |
| Contas a receber | Não existem | Ficam para a 2.5: fiado, lançamentos manuais, recebimento parcial, multa e juros |
| Financeiro | Contas a pagar | Fluxo de caixa realizado e projetado e resultado do mês (DRE gerencial) |
| Relatório do operador | Não existe | Por dia, semana e mês, mais o relatório de fechamento impresso |
| Auditoria | Espalhada (livro-razão, histórico de preço, acessos) | Uma linha do tempo única, à prova de adulteração |
| PDV | Uma tela dentro do programa | Programa separado, com instalador e atualização próprios |
| Queda da API | O caixa para | Troca sozinho para a API reserva e confere tudo quando a principal volta |
| Código | `Mercadinho.*` | `GerentAll.*` |

As telas de antes e depois estão na página de protótipos (o link fica na
mensagem de entrega e no README da 2.0).

---

## 3. Decisões tomadas

| # | Tema | Decisão | Consequência |
|---|---|---|---|
| D1 | Queda da API | **Só API reserva**, sem modo offline no caixa | Se a principal e a reserva caírem juntas, o caixa para. Em troca, não há venda sem estoque conferido. |
| D2 | Reformulação | **Produto e código** | Projetos `GerentAll.*`. O banco continua `gerentall` e quem tem a 1.0 instalada atualiza normalmente. |
| D3 | Fiado | **Forma "Fiado" no PDV, na versão 2.5** | Exige cliente identificado e crédito disponível. Gera a conta a receber na mesma transação da venda. Sai da 2.0 para ela ficar menor e chegar antes. |
| D4 | Relatório do operador | **Tela no gerenciamento e impressão no fechamento** | O fechamento gera uma "fotografia" que não muda depois e pode ser reimpressa como 2ª via. |

---

## 4. Fase 1: renomeação (feita)

- `src/Mercadinho.*` e `tests/Mercadinho.*` viraram `GerentAll.*`. A solução
  virou `GerentAll.slnx`.
- Dockerfile, CI e os scripts de empacotar, instalar e subir a API usam os
  nomes novos.
- **Compatibilidade:** o atualizador sobe a DLL que estiver instalada
  (`Mercadinho.Api.dll` da 1.x ou `GerentAll.Api.dll`). Ele também corrige o
  serviço systemd nos dois sentidos, inclusive quando a atualização falha e
  volta para a versão anterior.
- O nome do banco e o `UserSecretsId` não mudaram.
- **Aceite:** os 644 testes passam em Release.

---

## 5. Fase 2: GerentAll para qualquer negócio (feita)

> **Feito (backend):** ramo e módulos (`api/modulos`, filtro `[ExigeModulo]`),
> unidades da empresa (`api/unidades`, com casas decimais), produto ou serviço,
> "empresa" no lugar de "loja" nas mensagens. Banco: `01_estrutura.sql` e o
> script `atualizacoes/2026-12-18_qualquer_negocio.sql`, testado num MariaDB
> descartável (1.0 atualizada = instalação nova; rodar duas vezes não estraga).
> Os gatilhos repetem as regras no banco: serviço sem estoque, quantidade nas
> casas da unidade, unidade do sistema não se apaga. As telas ficam na fase 7.

### 5.1 Ramo do negócio

Em `loja_config`, o campo `nome_loja` passa a se chamar "nome da empresa" e
entra o campo `ramo`, com os ramos da tabela abaixo. O ramo só define os
**padrões** na instalação. Tudo continua editável depois.

| Ramo | Validade e lote | Balança | NF-e de entrada | Coletor | Fiado (2.5) | Serviços |
|---|:-:|:-:|:-:|:-:|:-:|:-:|
| Mercado ou mercearia | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| Loja de varejo (roupa, calçado, utilidades) | ❌ | ❌ | ✅ | ✅ | ✅ | ❌ |
| Material de construção | ❌ | ✅ | ✅ | ✅ | ✅ | ❌ |
| Farmácia ou drogaria | ✅ | ❌ | ✅ | ✅ | ❌ | ❌ |
| Restaurante ou lanchonete | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| Prestação de serviços (oficina, salão, assistência) | ❌ | ❌ | ✅ | ❌ | ✅ | ✅ |
| Distribuidora ou atacado | ✅ | ❌ | ✅ | ✅ | ✅ | ❌ |
| Outro | ❌ | ❌ | ✅ | ❌ | ❌ | ✅ |

**Regras**
- **RN-2.1:** trocar o ramo depois da instalação **não** liga nem desliga nada
  sozinho. O sistema mostra a lista do que mudaria e só aplica depois que o
  Admin confirma.
- **RN-2.2:** o ramo aparece nos relatórios e no cupom, porque sai junto com o
  nome da empresa. Nenhum texto do sistema diz "mercadinho". Onde dizia
  "loja", a 2.0 diz "empresa".

### 5.2 Módulos que ligam e desligam

Nova tabela `modulo` (`codigo`, `ativo`, `alterado_por`, `alterado_em`), com
estes códigos: `VALIDADE_LOTE`, `BALANCA`, `NFE_ENTRADA`, `COLETOR`, `PDV`,
`FIADO` e `SERVICOS`.

**Regras**
- **RN-2.3:** desligar um módulo **nunca apaga dados**. Ele some das telas, e
  as rotas da API respondem `403` com uma mensagem clara, por exemplo "O
  módulo Balança está desligado nas configurações".
- **RN-2.4:** com `VALIDADE_LOTE` desligado, o estoque continua organizado por
  lote por dentro. Cada entrada vira um lote sem validade, e a baixa segue a
  ordem em que os lotes entraram (FIFO). Assim, religar o módulo não exige
  migrar dados.
- **RN-2.5:** `FIADO` não pode ser desligado enquanto houver conta a receber
  em aberto. Isso evita uma dívida que ninguém mais vê.
- **RN-2.5a (2.0):** o código `FIADO` já existe no banco e na coluna da tabela
  acima, mas na 2.0 o módulo **não aparece, não liga e fica sempre
  desligado**, mesmo que o ramo o traga ou que exista uma linha ativa no
  banco. Pedir para ligá-lo responde "Fiado e contas a receber chega na versão
  2.5.". No PDV, o Ctrl+K avisa o mesmo. Na 2.5 basta tirar o módulo da lista
  dos que chegam depois (`PadroesDoRamo.ChegamDepois`).
- **RN-2.6:** `PDV` desligado recusa o login por código do operador e a
  abertura de caixa. As vendas antigas continuam nos relatórios.
- **RN-2.7:** toda mudança de módulo é registrada na auditoria (Fase 5).

### 5.3 Unidades configuráveis

A tabela `unidade`, que já existe, ganha as colunas `casas_decimais` (0 a 3),
`ativa` e `do_sistema`.

| Sigla | Nome | Casas | Do sistema | Exemplo |
|---|---|:-:|:-:|---|
| UN | Unidade | 0 | ✅ | 1 lata |
| KG | Quilograma | 3 | ✅ | 0,350 kg de queijo |
| L | Litro | 3 | ✅ | 2,5 L de óleo a granel |
| CX | Caixa | 0 | ✅ | 1 caixa com 12 |
| FD | Fardo | 0 | ✅ | 1 fardo |
| M | Metro | 2 | ✅ | 2,50 m de mangueira |
| M2 | Metro quadrado | 2 | ✅ | 12,75 m² de piso |
| PC | Peça | 0 | ✅ | 1 peça de roupa |
| PAR | Par | 0 | ✅ | 1 par de sapatos |
| SC | Saco | 0 | ✅ | 1 saco de cimento |
| H | Hora | 2 | ✅ | 1,50 h de mão de obra |
| *ROLO* | *criada pela empresa* | 0 | ❌ | 1 rolo de fio |

**Regras**
- **RN-2.8:** a sigla tem de 1 a 6 letras maiúsculas e não pode se repetir.
- **RN-2.9:** a quantidade vendida, comprada ou ajustada precisa respeitar as
  casas da unidade. Exemplo: 1,5 em `UN` é recusado. A regra fica no domínio
  e também numa `CHECK` do banco.
- **RN-2.10:** uma unidade em uso por algum produto não pode ser apagada, só
  desativada. Uma unidade desativada não aparece no cadastro novo, mas os
  produtos que já a usam continuam funcionando.
- **RN-2.11:** as casas de uma unidade em uso só podem **aumentar**. Diminuir
  deixaria quantidades já registradas inválidas.

### 5.4 Produto ou serviço

O produto ganha o campo `tipo`, com os valores `PRODUTO` e `SERVICO`. Esse
campo só aparece com o módulo `SERVICOS` ligado.

| | Produto | Serviço |
|---|---|---|
| Estoque, lote e validade | Sim | Não |
| Entra por NF-e ou pedido de compra | Sim | Não |
| Ponto de pedido e projeção de compra | Sim | Não |
| Vende no PDV | Sim, com baixa no estoque | Sim, sem baixa |
| Custo para a margem | Custo do lote | Custo informado (por exemplo, a mão de obra), opcional |
| Unidade típica | Qualquer | `H`, `UN` |

**Regras**
- **RN-2.12:** o tipo só pode mudar enquanto o item não tiver nenhuma
  movimentação de estoque nem venda.
- **RN-2.13:** um serviço não entra no inventário nem na curva ABC de estoque.
  Entra na curva ABC de faturamento.

**Exemplo:** na oficina, a "Troca de óleo (mão de obra)" é um serviço de
1,00 H a R$ 80,00, e o "Óleo 5W30 1 L" é um produto. Os dois vão no mesmo
cupom. O estoque baixa só o óleo.

**Aceite da fase 2:** criar uma empresa do ramo "Loja de varejo" e vender
uma peça de roupa sem validade nem balança. Criar uma do ramo "Serviços" e
vender mão de obra em horas. Desligar e religar `VALIDADE_LOTE` sem perder
nenhum lote.

---

## 6. Fase 3: contas a receber e fiado (vai para a 2.5)

> **Situação:** decidido em 16/12/2026 que o fiado entra na **versão 2.5**, não
> na 2.0. As regras abaixo continuam valendo como plano da 2.5. Na 2.0 só fica
> o lugar reservado: o código `FIADO` na tabela `modulo`, escondido e sempre
> desligado (RN-2.5a), e o Ctrl+K do PDV avisando que chega na 2.5. Os
> relatórios da fase 4 saem sem as linhas de fiado e ganham essas linhas na
> 2.5.

### 6.1 Dados novos

- **Cliente:** `fiado_liberado` (bool), `limite_credito` (R$),
  `prazo_dias` (1 a 120, padrão 30) e `fiado_suspenso_em` (preenchido pelo
  sistema quando há atraso).
- **`conta_receber`:** `numero`, `cliente_id`, `origem` (`VENDA_FIADO` ou
  `MANUAL`), `venda_id` (opcional), `descricao`, `valor`, `vencimento`,
  `situacao` (`ABERTA`, `PARCIAL`, `PAGA` ou `CANCELADA`), `criada_por` e
  `criada_em`.
- **`recebimento`:** `conta_id`, `valor_principal`, `multa`, `juros`,
  `desconto`, `forma`, `sessao_caixa_id` (quando o valor entra pelo caixa),
  `recebido_por` e `recebido_em`.
- **Configuração** em `loja_config`: `multa_atraso_pct` (0 a 2),
  `juros_mes_pct` (0 a 1) e `dias_tolerancia_fiado` (padrão 5).

"Vencida" **não** é guardada como situação: ela é calculada
(`vencimento < hoje` e saldo maior que zero). Assim, não fica dado velho no
banco.

### 6.2 Regras do fiado no PDV

- **RN-3.1:** fiado só com **cliente identificado** na venda, pelo código de 4
  letras ou pelo CPF.
- **RN-3.2:** o cliente precisa estar com `fiado_liberado`, não bloqueado e
  com o fiado não suspenso.
- **RN-3.3:** o valor em aberto somado à parte desta venda paga no fiado não
  pode passar do `limite_credito`.
- **RN-3.4:** o pagamento pode ser **dividido**. Por exemplo, uma parte em
  dinheiro e o resto no fiado. Só a parte no fiado conta no limite.
- **RN-3.5:** o gerente pode autorizar **passar do limite** com a senha dele,
  como já acontece no desconto. A autorização fica na venda e na auditoria.
- **RN-3.6:** a venda e a conta a receber são gravadas na **mesma transação**.
  Não existe venda no fiado sem conta, nem conta sem venda.
- **RN-3.7:** o vencimento é a data da venda mais o `prazo_dias` do cliente.
- **RN-3.8:** o operador vê só "Fiado disponível: R$ X". O histórico de
  dívidas do cliente é dado pessoal e só Gerente e Admin veem (LGPD,
  minimização).

**Exemplo 1 (dentro do limite):** a Dona Maria (código `K7QM`) tem limite de
R$ 500,00 e R$ 120,00 em aberto. Ela compra R$ 87,40 no fiado. Fica com
R$ 207,40 em aberto e o vencimento é daqui a 30 dias.

**Exemplo 2 (passaria do limite):** o mesmo cliente tem R$ 470,00 em aberto e
compra R$ 87,40. O sistema recusa com a mensagem "Fiado disponível:
R$ 30,00". O operador recebe R$ 57,40 em Pix e R$ 30,00 no fiado, e a venda
fecha.

### 6.3 Recebimento

- **RN-3.9:** o valor recebido é maior que zero e no máximo igual ao saldo
  com multa e juros. Recebimento parcial é permitido. A conta fica `PARCIAL`
  até zerar e então vira `PAGA`.
- **RN-3.10 (multa e juros):** a multa vale uma vez, depois do vencimento, e
  é de no máximo **2%**, o limite do CDC (art. 52, §1º) para relação de
  consumo. Os juros são de no máximo 1% ao mês, proporcionais aos dias. Os
  dois são calculados na hora do recebimento e aparecem separados. O gerente
  pode dispensá-los, e isso fica registrado como desconto.
- **RN-3.11:** um recebimento em **dinheiro no caixa** entra na gaveta. A
  fórmula passa a ser: abertura + vendas em dinheiro (já sem o troco) +
  recebimentos em dinheiro + suprimentos − sangrias. Um recebimento feito no
  gerenciamento não mexe em nenhuma gaveta.
- **RN-3.12:** um recebimento só pode ser **estornado** pelo Gerente, com
  motivo, e no mesmo dia. Depois disso, o caminho é um lançamento de ajuste.

**Exemplo 3 (atraso):** uma conta de R$ 200,00 venceu em 10/01 e foi paga em
25/01, com 15 dias de atraso. Multa de 2% = R$ 4,00. Juros de 1% ao mês por
15 dias = 200 × 0,01 × 15/30 = R$ 1,00. Total: **R$ 205,00**.

### 6.4 Suspensão automática

- **RN-3.13:** uma rotina diária (e também a consulta do PDV) suspende o fiado
  do cliente que tem conta vencida há mais de `dias_tolerancia_fiado`. Isso é
  diferente do **bloqueio manual**, que bloqueia o cliente em tudo.
- **RN-3.14:** quando a última conta vencida é paga, a suspensão sai sozinha.

### 6.5 Interação com o que já existe

- **RN-3.15:** cancelar uma venda no fiado cancela a conta, desde que ela não
  tenha recebimento. Se tiver, o cancelamento é recusado até o estorno.
- **RN-3.16:** uma **devolução** de item vendido no fiado abate o saldo da
  conta. Se ela já estiver paga, vira crédito ou dinheiro, como na 1.0.
- **RN-3.17:** um lançamento **manual** (por exemplo, serviço a prazo) exige
  descrição e é feito só pelo Gerente.

**Rotas:** `GET/POST /api/contas-a-receber`, `POST
/api/contas-a-receber/{id}/recebimentos`, `POST
/api/recebimentos/{id}/estorno`, `GET /api/clientes/{id}/credito` e, para o
PDV, `GET /api/pdv/clientes/{codigo}/credito`, que devolve só o disponível.

**Aceite da fase 3:** passar dos limites é recusado, a venda dividida
funciona, uma falha na gravação da conta desfaz a venda, a multa e os juros
batem com o exemplo 3 e a suspensão automática entra e sai sozinha.

---

## 7. Fase 4: fluxo de caixa, resultado e relatório do operador (feita)

> **Feito (backend, 17/12/2026):** resultado do período, fluxo de caixa
> realizado e projetado, relatório dos operadores, lista de fechamentos,
> fotografia do fechamento com 2ª via, taxa e prazo de cada forma de pagamento
> (`api/loja/formas-de-pagamento`) e tolerância de diferença no caixa (campo
> `toleranciaDiferencaCaixa` dos dados da empresa). Banco: `01_estrutura.sql`
> e o script `atualizacoes/2026-12-19_resultado_e_fechamento.sql`, testado num
> MariaDB descartável (1.0 atualizada = instalação nova; rodar duas vezes não
> estraga). O gatilho confere o SHA-256 da fotografia com `SHA2()` e recusa
> alterar ou apagar. As telas ficam na fase 7.
>
> **Decisões tomadas na implementação:**
> - **Despesas sem categoria:** a conta a pagar não tem categoria, então o
>   resultado agrupa as despesas pela descrição da conta (Aluguel, Luz...).
> - **Contas de mercadoria:** das contas ligadas a uma nota de entrada ou a um
>   pedido de compra, só os juros e a multa entram como despesa ("Juros e
>   multas de compras"). A mercadoria já está no custo das vendas; contar o
>   pagamento dela de novo dobraria o custo. Abatimento por devolução não é
>   pagamento e fica de fora.
> - **Custo:** o do lote baixado (o custo da entrada que criou o lote). Sem
>   ele, o preço de custo do cadastro que valia no dia da venda, pelo
>   histórico de preços (RN-4.1). Serviço usa o custo do cadastro e não entra
>   no aviso. A devolução de cliente devolve o custo do que voltou.
> - **Taxas:** calculadas em cada pagamento, sobre o valor recebido (sem o
>   troco). Sem nada configurado: dinheiro, Pix e vale sem taxa e na hora;
>   débito D+1 e crédito D+30 com a taxa média do cartão que já existia.
> - **Projeção:** começa **amanhã** (o realizado vai até hoje) e parte do
>   saldo que a empresa informa (`saldoInicial`, padrão 0), porque o sistema
>   não conhece o saldo do banco. Conta vencida entra no primeiro dia como
>   atrasada; a que vence hoje também pesa no primeiro dia.
> - **Cancelamentos:** o caixa ainda não registra itens nem vendas canceladas,
>   então o relatório do operador sai sem essa linha. Ela entra quando o
>   cancelamento for gravado (fase 6, PDV separado, ou fase 5, auditoria).
> - **Vendas lançadas à mão no estoque** não guardam preço e ficam fora do
>   resultado; o relatório avisa quantas foram.
> - **Fechamento:** a fotografia guarda o JSON completo, inclusive as linhas de
>   40 colunas (sem acento, para qualquer impressora térmica). Caixas fechados
>   antes da 2.0 não têm fotografia e a 2ª via avisa isso. O operador vê só a
>   2ª via dos turnos que abriu ou fechou; a gestão vê todas.

### 7.1 Dois regimes, duas perguntas

| Relatório | Pergunta | Regime | Quando a venda no fiado conta (a partir da 2.5) |
|---|---|---|---|
| **Resultado (DRE gerencial)** | "Ganhei dinheiro no mês?" | Competência | Na data da venda |
| **Fluxo de caixa** | "Vou ter dinheiro para pagar as contas?" | Caixa | Na data do recebimento |

### 7.2 Resultado (DRE gerencial)

```
  Receita bruta de vendas            (soma dos itens, antes dos descontos)
− Descontos concedidos               (item + cliente + venda)
− Devoluções de clientes
= Receita líquida
− Custo das mercadorias vendidas     (custo do lote baixado; serviço: custo informado)
= Lucro bruto                        (e margem bruta %)
− Despesas pagas no período          (contas a pagar, pela descrição)
− Taxas das formas de pagamento      (configuráveis: ex. débito 1,2%, crédito 3,1%)
= Resultado do período
```

- **RN-4.1:** o custo vem do lote baixado na venda (`venda_item.lote_id`).
  Um item sem lote usa o custo médio do produto naquela data, e o relatório
  avisa quantos itens entraram assim.
- **RN-4.2:** o relatório é **gerencial**. Ele não substitui a contabilidade
  e diz isso no rodapé.

### 7.3 Fluxo de caixa

- **Realizado:** o que entrou (vendas à vista, recebimentos) e o que saiu
  (contas pagas), dia a dia.
- **Projetado em 30, 60 e 90 dias:** contas a receber e a pagar em aberto,
  mais os **repasses** de cartão e Pix. Cada forma ganha dois parâmetros:
  prazo (por exemplo, Pix D+0, débito D+1, crédito D+30) e taxa.
- **RN-4.3:** uma conta vencida e não paga aparece na projeção como
  "atrasada", não como entrada certa.
- **RN-4.4:** se o saldo projetado ficar negativo, o dia aparece em vermelho,
  com a conta que causa o buraco.

### 7.4 Relatório do operador (dia, semana e mês)

O operador é o usuário que abriu a sessão de caixa. Uma venda pertence à
sessão em que foi feita.

| Indicador | Como é calculado |
|---|---|
| Vendas e ticket médio | Vendas finalizadas, total ÷ quantidade |
| Itens por venda | Média de itens por cupom |
| Por forma de pagamento | Dinheiro, Pix, Débito, Crédito, Vale (Fiado a partir da 2.5) |
| Descontos | Separados por item, cliente e venda, com **quem autorizou** |
| Cancelamentos | Itens cancelados e vendas canceladas (quantidade e R$), quando o caixa passar a registrá-los |
| Sangrias e suprimentos | Quantidade e R$ |
| Fiado concedido e recebido | R$ (a partir da 2.5) |
| Diferença de caixa | Contado − esperado, somado por sessão |

- **RN-4.5:** a semana vai de segunda a domingo e o mês é o do calendário,
  sempre no fuso da empresa (o `relogio.LocalTimeZone` que já existe).
- **RN-4.6:** o Operador **não** vê esse relatório no gerenciamento (ele não
  entra lá). Gerente e Admin veem todos os operadores e podem compará-los.
- **RN-4.7:** a **tolerância de diferença** é configurável (padrão R$ 2,00).
  Acima dela, o fechamento pede uma justificativa e o relatório marca a
  sessão.

### 7.5 Relatório de fechamento do caixa

- **RN-4.8:** ao fechar o caixa, a API gera o relatório e guarda uma
  **fotografia** em `relatorio_fechamento`: o JSON completo e o hash SHA-256
  dele. A fotografia não muda depois, mesmo que alguém estorne algo daquele
  dia. O estorno aparece no relatório do período, não no do fechamento.
- **RN-4.9:** a reimpressão sai com "2ª VIA" e a data em que foi reimpressa.
- **RN-4.10:** é impresso em 40 colunas, na mesma impressora do cupom.
- Na 2.0 o exemplo abaixo sai sem as linhas "Fiado" e "Recebimentos de
  fiado"; elas entram na 2.5.

```
========================================
        GERENTALL - FECHAMENTO
       Caixa 01 - Operador PDV 0003
  Aberto 16/12 08:02  Fechado 16/12 14:10
----------------------------------------
Vendas (112)                   3.482,90
  Dinheiro                       912,40
  Pix                          1.240,00
  Debito                         688,10
  Credito                        555,00
  Fiado                           87,40
Descontos                       -41,80
Cancelamentos (2 itens)          -12,98
----------------------------------------
GAVETA
  Abertura                       150,00
  Vendas em dinheiro             912,40
  Recebimentos de fiado           60,00
  Suprimentos                    100,00
  Sangrias                      -800,00
  Esperado                       422,40
  Contado                        421,90
  Diferenca                       -0,50
========================================
```

**Rotas:** `GET /api/relatorios/resultado`, `GET
/api/relatorios/fluxo-de-caixa`, `GET
/api/relatorios/operadores?periodo=Dia|Semana|Mes&data=`, `GET
/api/relatorios/fechamentos`, `GET /api/pdv/sessoes/{id}/relatorio` e `GET/PUT
/api/loja/formas-de-pagamento`. O fluxo aceita `de`, `ate`, `horizonte`
(30, 60 ou 90) e `saldoInicial`.

**Aceite da fase 4:** o DRE fecha com uma planilha feita à mão a partir dos
dados de exemplo, a fotografia do fechamento não muda depois de um estorno e
a diferença acima da tolerância exige justificativa. **Atendido nos testes:**
o resultado e o fluxo batem com a conta feita à mão (`ResultadoApiTests`), a
fotografia é só inclusão no banco e a 2ª via acusa alteração, e o fechamento
acima da tolerância volta 400 até vir a justificativa.

---

## 8. Fase 5: auditoria (feita)

> **Feito (backend, 17/12/2026):** tabela `auditoria` com cadeia de hash,
> gatilhos que registram as ações da tabela abaixo, consulta paginada e
> conferência da cadeia (`GET /api/auditoria/conferencia`), só do Admin.
> Banco: `01_estrutura.sql` e o script `atualizacoes/2026-12-20_auditoria.sql`,
> testado num MariaDB descartável (1.0 atualizada = instalação nova; rodar
> duas vezes não estraga; os 23 tipos de registro conferidos um a um e a
> cadeia refeita fora do banco com a mesma conta do .NET). As telas ficam na
> fase 7.
>
> **Decisões tomadas na implementação:**
> - **Quem grava:** as mudanças nos dados são registradas por **gatilhos no
>   banco** (como o histórico de preços), então nenhuma tela ou caminho novo
>   escapa. A aplicação diz quem, de onde e o IP (`@usuario_id`, `@origem`,
>   `@ip`) antes de gravar. Backup, restauração e atualização não mudam
>   dados: esses a API registra.
> - **Origem:** pela rota. `/api/pdv/leitor` é o COLETOR, o resto de
>   `/api/pdv` é o PDV, as outras rotas são o GERENCIAMENTO. Fora de uma
>   requisição (backup automático, limpeza) é SISTEMA, a quarta origem.
> - **Coluna `grupo`** além das do plano, para o filtro da tela, e
>   `hash_anterior`, para a conferência saber onde a cadeia começa depois da
>   limpeza de 5 anos.
> - **Cadeia de hash:** o gatilho põe a hora e o hash (o que a aplicação
>   mandar é ignorado). A tabela `auditoria_cadeia` guarda o último hash e é
>   travada a cada gravação: duas ao mesmo tempo entram uma depois da outra.
>   Antes e depois entram no hash pelo SHA-256 deles, então não dá para
>   passar texto de um campo para o outro sem quebrar a conta.
> - **Conferência:** refaz o hash de cada linha e aponta a primeira alterada,
>   a que ficou sem a anterior (linha tirada do meio), o começo apagado fora
>   da limpeza e o fim apagado (o último hash guardado não bate). O usuário
>   do banco da API não tem `DROP` nem `TRUNCATE`; quem tiver e zerar a
>   tabela também é pego.
> - **RN-5.4:** a API apaga uma vez por dia o que passou de 5 anos. O
>   gatilho só deixa apagar linha com mais de 5 anos. A limpeza é registrada
>   **antes** de apagar, com o hash da última linha que sai (a conferência
>   começa dele).
> - **Fechamento do caixa:** um registro por fechamento, com o esperado, o
>   contado, a diferença e a justificativa, tirados da fotografia (fase 4).
> - **Estorno:** é a devolução de cliente (dinheiro, Pix, troca ou vale).
> - **Cancelamento:** o gatilho já registra a venda cancelada; o caixa ainda
>   não cancela (fase 6).
> - **Bloqueio de cliente:** só o id e o sim/não. O motivo fica fora, porque
>   é texto livre e pode ter dado pessoal (RN-5.3).
> - **Restauração:** o pedido fica no banco de antes (vai para o backup
>   "antes de restaurar"); a restauração feita é anotada quando a API sobe,
>   já no banco restaurado. A atualização: o preparo e, ao subir, a versão
>   em uso (uma vez por versão).
> - **Também registrados:** a tolerância de diferença no caixa e a cópia do
>   backup baixada (leva os dados da loja inteira para fora).
> - **Troca para a API reserva** entra na fase 6, com a API reserva.

Nova tabela `auditoria`, só de inclusão: `quando`, `usuario_id`, `origem`
(`GERENCIAMENTO`, `PDV` ou `COLETOR`), `acao`, `entidade`, `entidade_id`,
`antes` (JSON), `depois` (JSON), `ip` e `hash`.

| Grupo | Ações registradas |
|---|---|
| Preços e produtos | Preço de venda, custo, tipo, unidade, ativação |
| Estoque | Ajuste, perda, inventário |
| Caixa | Abertura, fechamento com diferença, sangria, suprimento, cancelamento |
| Descontos e crédito | Descontos autorizados e estorno (fiado acima do limite e dispensa de multa e juros entram na 2.5) |
| Pessoas | Usuários (criar, perfil, senha redefinida), bloqueio de cliente |
| Sistema | Módulos, ramo, backup, restauração, atualização, troca para a API reserva |

**Regras**
- **RN-5.1:** gatilhos no banco recusam `UPDATE` e `DELETE` na `auditoria`.
- **RN-5.2 (cadeia de hash):** cada linha guarda
  `SHA-256(hash_anterior + conteúdo)`. Uma rotina de conferência aponta a
  primeira linha adulterada, se houver.
- **RN-5.3 (LGPD):** a auditoria guarda o **id** do cliente, nunca o CPF nem o
  endereço. A tela mostra o nome no momento da consulta.
- **RN-5.4:** os registros ficam guardados por 5 anos e depois são apagados,
  num processo que também fica registrado.
- **RN-5.5:** a tela de auditoria é só do Admin.

**Rota:** `GET /api/auditoria?de=&ate=&usuario=&grupo=&texto=&pagina=&tamanho=`,
paginada (até 100 por página, do mais novo para o mais velho), e `GET
/api/auditoria/conferencia`. O texto procura no que foi gravado e na descrição
da ação ("preço" acha as alterações de produto).

---

## 9. Fase 6: PDV como programa separado, API reserva e conferência (6a e 6b feitas)

> **Feito (6a, backend, modo A: mesmo banco, 17/12/2026):** chave de
> idempotência, registro de terminais, versão mínima do PDV e troca de API na
> auditoria. Banco: `01_estrutura.sql` e o script
> `atualizacoes/2026-12-21_pdv_terminais_e_chaves.sql`, testado num MariaDB
> descartável (1.0 atualizada = instalação nova; rodar duas vezes não estraga).
> Testado também com **duas instâncias da API de verdade** no mesmo banco, com
> o usuário de banco de permissões limitadas: código gerado numa e pareado na
> outra, autorização de desconto emitida numa e usada na outra, e venda
> reenviada à outra sem duplicar (12 envios ao mesmo tempo da mesma chave
> deram 1 venda e o estoque saiu uma vez).
>
> **Feito (6b, backend, modo B: reserva com banco próprio, 17/12/2026):**
> numeração em duas faixas, API reserva com porta de entrada (RN-6.8),
> exportação, conferidor e pendências. Testado num MariaDB descartável com
> **duas APIs e dois bancos de verdade** (principal e réplica restaurada de
> dump): vendas 900000..900002 na reserva, sangria, suprimento e fechamento
> do caixa lá; exportação; conferência na principal; reconferência do mesmo
> pacote (nada duplica); pacote adulterado (pendência crítica uma vez só);
> cadeia de hash da auditoria intacta; segunda réplica já nasce com a
> numeração da contingência acima do que foi importado.
>
> **Falta (7 e 8):** o programa **GerentAll PDV** (9.1), o menu de
> configuração (9.3), a consulta de `/health/ready` a cada 5 s e a troca e a
> volta automáticas (RN-6.5 e RN-6.7), a geração da chave de idempotência e
> os cabeçalhos `X-Terminal` e `X-Versao-Pdv` são do cliente (fase 7). **Fica
> para o instalador (fase 8):** a segunda instância da API, a **cópia horária
> da réplica** (restaurar o backup da principal na reserva) e a automação
> que encadeia exportar da reserva e conferir na principal (hoje são duas
> chamadas: `GET /api/contingencia/exportacao` na reserva e
> `POST /api/contingencia/conferir` na principal, as duas só do Admin). A
> conferência usa o `migracao.cnf` e o cliente do MariaDB da principal, o
> mesmo do backup.
>
> **Decisões da 6b:**
> - **Numeração por sequências, não por AUTO_INCREMENT.** `seq_venda_numero`
>   (1 a 899.999) e `seq_venda_contingencia` (a partir de 900.000), sem cache
>   e sem ciclo. O `numero` da venda **não tem `DEFAULT NEXTVAL`**: a
>   restauração de dump (`LOCK TABLES`) falha com esse default. A API chama
>   `NEXTVAL` dentro da transação; insert em SQL puro precisa chamar o
>   `NEXTVAL` também (o `02_dados_exemplo.sql` já chama). Um AUTO_INCREMENT
>   com 900000 explícito faria a próxima venda normal virar 900001.
> - **Porta da reserva (`Reserva:BancoProprio=true`):** só passam o login e
>   as operações de caixa (abrir, fechar, sangria, suprimento, venda,
>   autorização de desconto, troca de API e leitor); todo o resto que
>   escreve volta 409 "só as operações de caixa". Ler é livre. Venda,
>   sangria e suprimento **exigem a chave de idempotência** (400 sem ela).
>   A primeira operação de caixa depois do login marca o início da
>   contingência (`contingencia`, auditoria `CONTINGENCIA_INICIADA`).
> - **Turno:** a reserva continua o turno que estava aberto na réplica (mesmo
>   id). Na conferência, a principal **fecha o turno com o valor contado na
>   reserva e recalcula o esperado**; se não fechar (por exemplo, diferença
>   acima da tolerância sem justificativa), abre a pendência
>   `FECHAMENTO_NA_RESERVA`. Turno aberto na reserva e desconhecido da
>   principal trava a conferência (409, "feche o caixa na reserva").
> - **Conferência:** backup antes (`antes-de-conferir`; sem backup, não roda),
>   pacote validado antes do backup, eventos por ordem de hora (suprimento,
>   venda, sangria), tudo pela chave: o que já existe é ignorado e a mesma
>   chave com outro conteúdo é pendência crítica. A venda reaplica as regras
>   no banco da principal: baixa só o estoque que existe (`ESTOQUE`), mantém o
>   preço praticado (`PRECO`), lote só se ainda tem saldo, cliente apagado
>   vira vazio e número repetido ganha número normal (`NUMERO_REPETIDO`).
>   Sangria e suprimento passam pelos gatilhos; recusa vira `NAO_IMPORTADA`.
>   A numeração da contingência avança (`SETVAL`) para a próxima réplica não
>   repetir número. A auditoria da reserva **não** é importada (a cadeia de
>   hash da principal fica intacta); só as trocas de API são registradas de
>   novo, uma vez por contingência. A pendência tem chave única, então
>   reconferir não abre pendência repetida.
> - **Pendências:** `GET /api/contingencia/pendencias` e
>   `POST /api/contingencia/pendencias/{id}/resolver` (Admin ou Gerente,
>   auditoria `PENDENCIA_RESOLVIDA`).
> - **Limites da réplica velha (documentados, não corrigidos):** terminal
>   revogado depois do último backup ainda funciona na reserva; terminal
>   pareado depois dele leva 403; usuários alterados depois dele também
>   valem como no backup; vendas em dinheiro feitas na principal depois do
>   backup são desconhecidas da reserva, então o esperado em caixa lá fica
>   errado (a principal recalcula na importação).
> - **Achado pelo teste no banco real:** o fechamento do caixa gravava o
>   relatório antes do UPDATE do turno e o gatilho recusava (500). Agora o
>   turno é salvo primeiro, na mesma transação.
>
> **Decisões tomadas na implementação:**
> - **Despesas sem categoria:** a conta a pagar não tem categoria, então o
>   resultado agrupa as despesas pela descrição da conta (Aluguel, Luz...).
> - **Contas de mercadoria:** das contas ligadas a uma nota de entrada ou a um
>   pedido de compra, só os juros e a multa entram como despesa ("Juros e
>   multas de compras"). A mercadoria já está no custo das vendas; contar o
>   pagamento dela de novo dobraria o custo. Abatimento por devolução não é
>   pagamento e fica de fora.
> - **Custo:** o do lote baixado (o custo da entrada que criou o lote). Sem
>   ele, o preço de custo do cadastro que valia no dia da venda, pelo
>   histórico de preços (RN-4.1). Serviço usa o custo do cadastro e não entra
>   no aviso. A devolução de cliente devolve o custo do que voltou.
> - **Taxas:** calculadas em cada pagamento, sobre o valor recebido (sem o
>   troco). Sem nada configurado: dinheiro, Pix e vale sem taxa e na hora;
>   débito D+1 e crédito D+30 com a taxa média do cartão que já existia.
> - **Projeção:** começa **amanhã** (o realizado vai até hoje) e parte do
>   saldo que a empresa informa (`saldoInicial`, padrão 0), porque o sistema
>   não conhece o saldo do banco. Conta vencida entra no primeiro dia como
>   atrasada; a que vence hoje também pesa no primeiro dia.
> - **Cancelamentos:** o caixa ainda não registra itens nem vendas canceladas,
>   então o relatório do operador sai sem essa linha. Ela entra quando o
>   cancelamento for gravado (fase 6, PDV separado, ou fase 5, auditoria).
> - **Vendas lançadas à mão no estoque** não guardam preço e ficam fora do
>   resultado; o relatório avisa quantas foram.
> - **Fechamento:** a fotografia guarda o JSON completo, inclusive as linhas de
>   40 colunas (sem acento, para qualquer impressora térmica). Caixas fechados
>   antes da 2.0 não têm fotografia e a 2ª via avisa isso. O operador vê só a
>   2ª via dos turnos que abriu ou fechou; a gestão vê todas.

### 7.1 Dois regimes, duas perguntas

| Relatório | Pergunta | Regime | Quando a venda no fiado conta (a partir da 2.5) |
|---|---|---|---|
| **Resultado (DRE gerencial)** | "Ganhei dinheiro no mês?" | Competência | Na data da venda |
| **Fluxo de caixa** | "Vou ter dinheiro para pagar as contas?" | Caixa | Na data do recebimento |

### 7.2 Resultado (DRE gerencial)

```
  Receita bruta de vendas            (soma dos itens, antes dos descontos)
− Descontos concedidos               (item + cliente + venda)
− Devoluções de clientes
= Receita líquida
− Custo das mercadorias vendidas     (custo do lote baixado; serviço: custo informado)
= Lucro bruto                        (e margem bruta %)
− Despesas pagas no período          (contas a pagar, pela descrição)
− Taxas das formas de pagamento      (configuráveis: ex. débito 1,2%, crédito 3,1%)
= Resultado do período
```

- **RN-4.1:** o custo vem do lote baixado na venda (`venda_item.lote_id`).
  Um item sem lote usa o custo médio do produto naquela data, e o relatório
  avisa quantos itens entraram assim.
- **RN-4.2:** o relatório é **gerencial**. Ele não substitui a contabilidade
  e diz isso no rodapé.

### 7.3 Fluxo de caixa

- **Realizado:** o que entrou (vendas à vista, recebimentos) e o que saiu
  (contas pagas), dia a dia.
- **Projetado em 30, 60 e 90 dias:** contas a receber e a pagar em aberto,
  mais os **repasses** de cartão e Pix. Cada forma ganha dois parâmetros:
  prazo (por exemplo, Pix D+0, débito D+1, crédito D+30) e taxa.
- **RN-4.3:** uma conta vencida e não paga aparece na projeção como
  "atrasada", não como entrada certa.
- **RN-4.4:** se o saldo projetado ficar negativo, o dia aparece em vermelho,
  com a conta que causa o buraco.

### 7.4 Relatório do operador (dia, semana e mês)

O operador é o usuário que abriu a sessão de caixa. Uma venda pertence à
sessão em que foi feita.

| Indicador | Como é calculado |
|---|---|
| Vendas e ticket médio | Vendas finalizadas, total ÷ quantidade |
| Itens por venda | Média de itens por cupom |
| Por forma de pagamento | Dinheiro, Pix, Débito, Crédito, Vale (Fiado a partir da 2.5) |
| Descontos | Separados por item, cliente e venda, com **quem autorizou** |
| Cancelamentos | Itens cancelados e vendas canceladas (quantidade e R$), quando o caixa passar a registrá-los |
| Sangrias e suprimentos | Quantidade e R$ |
| Fiado concedido e recebido | R$ (a partir da 2.5) |
| Diferença de caixa | Contado − esperado, somado por sessão |

- **RN-4.5:** a semana vai de segunda a domingo e o mês é o do calendário,
  sempre no fuso da empresa (o `relogio.LocalTimeZone` que já existe).
- **RN-4.6:** o Operador **não** vê esse relatório no gerenciamento (ele não
  entra lá). Gerente e Admin veem todos os operadores e podem compará-los.
- **RN-4.7:** a **tolerância de diferença** é configurável (padrão R$ 2,00).
  Acima dela, o fechamento pede uma justificativa e o relatório marca a
  sessão.

### 7.5 Relatório de fechamento do caixa

- **RN-4.8:** ao fechar o caixa, a API gera o relatório e guarda uma
  **fotografia** em `relatorio_fechamento`: o JSON completo e o hash SHA-256
  dele. A fotografia não muda depois, mesmo que alguém estorne algo daquele
  dia. O estorno aparece no relatório do período, não no do fechamento.
- **RN-4.9:** a reimpressão sai com "2ª VIA" e a data em que foi reimpressa.
- **RN-4.10:** é impresso em 40 colunas, na mesma impressora do cupom.
- Na 2.0 o exemplo abaixo sai sem as linhas "Fiado" e "Recebimentos de
  fiado"; elas entram na 2.5.

```
========================================
        GERENTALL - FECHAMENTO
       Caixa 01 - Operador PDV 0003
  Aberto 16/12 08:02  Fechado 16/12 14:10
----------------------------------------
Vendas (112)                   3.482,90
  Dinheiro                       912,40
  Pix                          1.240,00
  Debito                         688,10
  Credito                        555,00
  Fiado                           87,40
Descontos                       -41,80
Cancelamentos (2 itens)          -12,98
----------------------------------------
GAVETA
  Abertura                       150,00
  Vendas em dinheiro             912,40
  Recebimentos de fiado           60,00
  Suprimentos                    100,00
  Sangrias                      -800,00
  Esperado                       422,40
  Contado                        421,90
  Diferenca                       -0,50
========================================
```

**Rotas:** `GET /api/relatorios/resultado`, `GET
/api/relatorios/fluxo-de-caixa`, `GET
/api/relatorios/operadores?periodo=Dia|Semana|Mes&data=`, `GET
/api/relatorios/fechamentos`, `GET /api/pdv/sessoes/{id}/relatorio` e `GET/PUT
/api/loja/formas-de-pagamento`. O fluxo aceita `de`, `ate`, `horizonte`
(30, 60 ou 90) e `saldoInicial`.

**Aceite da fase 4:** o DRE fecha com uma planilha feita à mão a partir dos
dados de exemplo, a fotografia do fechamento não muda depois de um estorno e
a diferença acima da tolerância exige justificativa. **Atendido nos testes:**
o resultado e o fluxo batem com a conta feita à mão (`ResultadoApiTests`), a
fotografia é só inclusão no banco e a 2ª via acusa alteração, e o fechamento
acima da tolerância volta 400 até vir a justificativa.

---

## 8. Fase 5: auditoria (feita)

> **Feito (backend, 17/12/2026):** tabela `auditoria` com cadeia de hash,
> gatilhos que registram as ações da tabela abaixo, consulta paginada e
> conferência da cadeia (`GET /api/auditoria/conferencia`), só do Admin.
> Banco: `01_estrutura.sql` e o script `atualizacoes/2026-12-20_auditoria.sql`,
> testado num MariaDB descartável (1.0 atualizada = instalação nova; rodar
> duas vezes não estraga; os 23 tipos de registro conferidos um a um e a
> cadeia refeita fora do banco com a mesma conta do .NET). As telas ficam na
> fase 7.
>
> **Decisões tomadas na implementação:**
> - **Quem grava:** as mudanças nos dados são registradas por **gatilhos no
>   banco** (como o histórico de preços), então nenhuma tela ou caminho novo
>   escapa. A aplicação diz quem, de onde e o IP (`@usuario_id`, `@origem`,
>   `@ip`) antes de gravar. Backup, restauração e atualização não mudam
>   dados: esses a API registra.
> - **Origem:** pela rota. `/api/pdv/leitor` é o COLETOR, o resto de
>   `/api/pdv` é o PDV, as outras rotas são o GERENCIAMENTO. Fora de uma
>   requisição (backup automático, limpeza) é SISTEMA, a quarta origem.
> - **Coluna `grupo`** além das do plano, para o filtro da tela, e
>   `hash_anterior`, para a conferência saber onde a cadeia começa depois da
>   limpeza de 5 anos.
> - **Cadeia de hash:** o gatilho põe a hora e o hash (o que a aplicação
>   mandar é ignorado). A tabela `auditoria_cadeia` guarda o último hash e é
>   travada a cada gravação: duas ao mesmo tempo entram uma depois da outra.
>   Antes e depois entram no hash pelo SHA-256 deles, então não dá para
>   passar texto de um campo para o outro sem quebrar a conta.
> - **Conferência:** refaz o hash de cada linha e aponta a primeira alterada,
>   a que ficou sem a anterior (linha tirada do meio), o começo apagado fora
>   da limpeza e o fim apagado (o último hash guardado não bate). O usuário
>   do banco da API não tem `DROP` nem `TRUNCATE`; quem tiver e zerar a
>   tabela também é pego.
> - **RN-5.4:** a API apaga uma vez por dia o que passou de 5 anos. O
>   gatilho só deixa apagar linha com mais de 5 anos. A limpeza é registrada
>   **antes** de apagar, com o hash da última linha que sai (a conferência
>   começa dele).
> - **Fechamento do caixa:** um registro por fechamento, com o esperado, o
>   contado, a diferença e a justificativa, tirados da fotografia (fase 4).
> - **Estorno:** é a devolução de cliente (dinheiro, Pix, troca ou vale).
> - **Cancelamento:** o gatilho já registra a venda cancelada; o caixa ainda
>   não cancela (fase 6).
> - **Bloqueio de cliente:** só o id e o sim/não. O motivo fica fora, porque
>   é texto livre e pode ter dado pessoal (RN-5.3).
> - **Restauração:** o pedido fica no banco de antes (vai para o backup
>   "antes de restaurar"); a restauração feita é anotada quando a API sobe,
>   já no banco restaurado. A atualização: o preparo e, ao subir, a versão
>   em uso (uma vez por versão).
> - **Também registrados:** a tolerância de diferença no caixa e a cópia do
>   backup baixada (leva os dados da loja inteira para fora).
> - **Troca para a API reserva** entra na fase 6, com a API reserva.

Nova tabela `auditoria`, só de inclusão: `quando`, `usuario_id`, `origem`
(`GERENCIAMENTO`, `PDV` ou `COLETOR`), `acao`, `entidade`, `entidade_id`,
`antes` (JSON), `depois` (JSON), `ip` e `hash`.

| Grupo | Ações registradas |
|---|---|
| Preços e produtos | Preço de venda, custo, tipo, unidade, ativação |
| Estoque | Ajuste, perda, inventário |
| Caixa | Abertura, fechamento com diferença, sangria, suprimento, cancelamento |
| Descontos e crédito | Descontos autorizados e estorno (fiado acima do limite e dispensa de multa e juros entram na 2.5) |
| Pessoas | Usuários (criar, perfil, senha redefinida), bloqueio de cliente |
| Sistema | Módulos, ramo, backup, restauração, atualização, troca para a API reserva |

**Regras**
- **RN-5.1:** gatilhos no banco recusam `UPDATE` e `DELETE` na `auditoria`.
- **RN-5.2 (cadeia de hash):** cada linha guarda
  `SHA-256(hash_anterior + conteúdo)`. Uma rotina de conferência aponta a
  primeira linha adulterada, se houver.
- **RN-5.3 (LGPD):** a auditoria guarda o **id** do cliente, nunca o CPF nem o
  endereço. A tela mostra o nome no momento da consulta.
- **RN-5.4:** os registros ficam guardados por 5 anos e depois são apagados,
  num processo que também fica registrado.
- **RN-5.5:** a tela de auditoria é só do Admin.

**Rota:** `GET /api/auditoria?de=&ate=&usuario=&grupo=&texto=&pagina=&tamanho=`,
paginada (até 100 por página, do mais novo para o mais velho), e `GET
/api/auditoria/conferencia`. O texto procura no que foi gravado e na descrição
da ação ("preço" acha as alterações de produto).

---

## 9. Fase 6: PDV como programa separado, API reserva e conferência (6a e 6b feitas)

> **Feito (6a, backend, modo A: mesmo banco, 17/12/2026):** chave de
> idempotência, registro de terminais, versão mínima do PDV e troca de API na
> auditoria. Banco: `01_estrutura.sql` e o script
> `atualizacoes/2026-12-21_pdv_terminais_e_chaves.sql`, testado num MariaDB
> descartável (1.0 atualizada = instalação nova; rodar duas vezes não estraga).
> Testado também com **duas instâncias da API de verdade** no mesmo banco, com
> o usuário de banco de permissões limitadas: código gerado numa e pareado na
> outra, autorização de desconto emitida numa e usada na outra, e venda
> reenviada à outra sem duplicar (12 envios ao mesmo tempo da mesma chave
> deram 1 venda e o estoque saiu uma vez).
>
> **Falta (6b e 7):** o **modo B** (réplica, contingência, numeração a partir
> de 900.000, conferidor e pendências, 9.6) é um subsistema à parte e fica para
> um segundo commit. O programa **GerentAll PDV** (9.1), o menu de configuração
> (9.3), a consulta de `/health/ready` a cada 5 s e a troca e a volta
> automáticas (RN-6.5 e RN-6.7) são do cliente e entram na fase 7. A segunda
> instância da API e o instalador dela entram na fase 8.
>
> **Decisões tomadas na implementação:**
> - **Nada de estado só na memória de uma API.** Com duas APIs no mesmo banco,
>   o que vive só na memória de uma não vale na outra. A **autorização do
>   gerente para o desconto** era um dicionário em memória; agora é um token
>   assinado (HMAC-SHA256, chave derivada da `Jwt:Chave`), então a venda com
>   desconto autorizada numa API fecha na outra. **As duas APIs precisam da
>   mesma `Jwt:Chave`** (a reserva também derruba os logins se a chave for
>   outra). O **código de pareamento** fica no banco. Continuam por instância,
>   e isso não atrapalha a troca: o **leitor do celular** (a leitura do coletor
>   fica na API que o celular usa), o **cache de módulos** (até 30 s de atraso
>   para ver um módulo ligado na outra) e o **limite de tentativas** de login e
>   de pareamento (conta por API).
> - **Chave de idempotência (RN-6.6):** campo opcional `chaveDeIdempotencia`
>   (UUID) na venda, na sangria e no suprimento. A chave é procurada **antes de
>   tudo**: o reenvio chega depois de a autorização do desconto vencer ou de o
>   caixa fechar, e mesmo assim devolve a venda gravada, igual à primeira
>   resposta. A mesma chave com **outro conteúdo** (itens, quantidades,
>   pagamentos, descontos, cliente ou outro operador) é **409**. Duas
>   requisições ao mesmo tempo: a segunda acha a primeira com o turno travado,
>   e o índice único (`uq_venda_chave`) é a segunda barreira. Venda recusada
>   (estoque, por exemplo) não gasta a chave. Venda sem chave continua como
>   antes. **Fechar o caixa** não leva chave: um reenvio acha o turno já
>   fechado (409) e a fotografia do fechamento sai de
>   `GET /api/pdv/sessoes/{id}/relatorio`; não duplica dinheiro.
> - **Terminais (RN-6.1 e RN-6.2):** o Admin gera o código com
>   `POST /api/terminais/codigos` (6 dígitos, 10 minutos, uma vez) e vê e
>   revoga em `GET /api/terminais` e `DELETE /api/terminais/{id}`. O PDV troca o
>   código por um token em `POST /api/terminais/parear`, **sem login** (ele
>   ainda não tem como entrar) e com o limite de tentativas por IP do login. O
>   token vai no cabeçalho `X-Terminal`. O banco guarda **só o SHA-256** do
>   código e do token. O código é consumido num `UPDATE` só com todas as
>   condições, então não passa duas vezes nem com duas APIs. Terminal revogado
>   cai na hora (403) e o código que sobrou morre junto.
> - **O terminal representa um caixa.** Abrir, vender, fechar, sangria e
>   suprimento usam o caixa do terminal. Por enquanto só existe o "Caixa 1", e o
>   terminal pega o primeiro caixa ativo; escolher outro caixa vem com o menu do
>   PDV (fase 7).
> - **Isto muda o que já funciona:** com `Pdv:ExigirTerminal` ligado (o
>   padrão), o PDV atual **não abre caixa nem vende** até a fase 7 trazer o
>   pareamento. Em desenvolvimento, `Pdv:ExigirTerminal=false` desliga a
>   exigência. Consultar o caixa e produtos não exige terminal.
> - **Versão mínima (RN-6.4):** `Pdv:VersaoMinima` na configuração. O PDV manda
>   a versão em `X-Versao-Pdv`; mais antiga que a mínima (ou ilegível) não abre
>   caixa (409). A mínima também aparece em `GET /api/sistema/versao`.
> - **Troca de API (RN-6.9):** o cliente decide, então avisa em
>   `POST /api/pdv/troca-de-api` (de, para, motivo). A auditoria ganhou
>   `API_TROCADA` e os gatilhos `TERMINAL_CRIADO`, `TERMINAL_PAREADO` e
>   `TERMINAL_REVOGADO`.
> - **Auditoria e conexões do pool:** o teste com banco de verdade mostrou que
>   um comando SQL direto herdava a origem e o IP da requisição anterior da
>   mesma conexão. Agora toda conexão aberta pelo EF recebe quem, de onde e o
>   IP antes de qualquer comando.
> - **Para a fase 7:** o PDV precisa gerar a chave (UUID) de cada venda,
>   sangria e suprimento **antes** de enviar e reenviar a mesma chave, guardar
>   o token do terminal no armazenamento seguro e mandar `X-Terminal` e
>   `X-Versao-Pdv` em toda chamada.

### 9.1 Programa "GerentAll PDV"

- É um alvo separado do Flutter (`lib/main_pdv.dart`) que compartilha o
  código do caixa com o programa de gestão. Tem instalador, ícone e atalho
  próprios ("GerentAll PDV").
- Não contém as telas de gestão, então o Operador não tem por onde chegar
  nelas.

### 9.2 Registro do terminal

- **RN-6.1:** só um computador **registrado** abre caixa. O Admin gera um
  **código de pareamento** de 6 dígitos, válido por 10 minutos e de uso
  único. O PDV digita o código e recebe um token de terminal, que fica
  guardado no armazenamento seguro do sistema.
- **RN-6.2:** o Admin vê os terminais registrados e pode revogar qualquer um.

### 9.3 Menu de configuração do PDV

O menu abre com a senha do Gerente ou do Admin. Ele tem:

| Item | O que faz |
|---|---|
| Versão | A versão instalada e a mínima exigida pela API |
| Procurar atualização | Lê o manifesto assinado, baixa o pacote `pdv`, confere a assinatura e instala |
| API principal | Endereço, mais o botão **Testar** (tempo de resposta e versão) |
| API reserva | O mesmo, para o segundo endereço |
| Caixa | Qual caixa este terminal representa |
| Impressora | A impressora do cupom e do relatório, mais uma página de teste |

- **RN-6.3:** o PDV só se atualiza com o **caixa fechado**.
- **RN-6.4:** a API informa a versão mínima do PDV. Um PDV mais antigo que
  ela não abre caixa e oferece a atualização.

### 9.4 API reserva: dois modos

| Modo | Topologia | Cobre | Conferência na volta |
|---|---|---|---|
| **A: mesmo banco** (recomendado para começar) | Segunda instância da API em outro computador, apontando para o mesmo MariaDB | Queda do processo ou do computador da API | Não precisa, porque o banco é um só |
| **B: banco próprio** (contingência) | API reserva com uma réplica MariaDB, atualizada a cada backup | Queda do servidor inteiro (API e banco) | Sim, pelo conferidor (9.6) |

### 9.5 Regras de troca

- **RN-6.5:** o PDV consulta `GET /health/ready` a cada 5 s quando está
  parado. Com **2 falhas seguidas** (limite de 3 s cada), ele troca para a
  reserva e mostra uma faixa amarela, "Usando API reserva".
- **RN-6.6:** cada venda leva uma **chave de idempotência** (UUID gerado no
  PDV). Se a queda acontecer durante o envio, o PDV reenvia à reserva com a
  mesma chave, e a venda nunca fica duplicada.
- **RN-6.7:** a volta para a principal acontece **só entre vendas**, nunca no
  meio de uma, e depois de 60 s seguidos com a principal respondendo.
- **RN-6.8 (modo B):** em contingência, a reserva aceita só as operações de
  caixa: vender, receber, sangria, suprimento e fechar. Cadastros e preços
  ficam congelados. As vendas usam uma **numeração própria** (a partir de
  900.000), para não colidir com a da principal.
- **RN-6.9:** toda troca de API é registrada na auditoria, com o motivo.

### 9.6 Backup e conferidor (modo B)

1. **Backup de segurança:** a principal gera um backup a cada hora, e a
   reserva o restaura como sua réplica. Ao **entrar** em contingência, a
   reserva marca o ponto de partida.
2. **Na volta:** antes de aceitar vendas de novo, a principal faz um backup
   de si mesma, que é o ponto de retorno se a conferência der errado.
3. **Conferência:** o conferidor busca na reserva tudo o que ela gravou desde
   o ponto de partida e aplica na principal pela chave de idempotência. O que
   já existe é ignorado.
4. **Divergências** viram pendências para o Admin. **Nada é sobrescrito em
   silêncio.**

| Divergência | O que o conferidor faz |
|---|---|
| Venda nova na reserva | Importa, com o número da contingência |
| Estoque ficaria negativo na principal | Importa a venda e abre uma pendência de ajuste de estoque |
| Fiado acima do limite, a partir da 2.5 (outro caixa vendeu na principal) | Importa e abre uma pendência para o Gerente |
| Preço diferente entre os dois bancos | Mantém o preço **praticado** na venda (é o que o cliente pagou) e registra |
| Mesma chave de idempotência com conteúdo diferente | **Não importa** e abre uma pendência crítica |

5. **Substituição:** depois de conferir, a réplica da reserva é **trocada**
   por um backup novo da principal. O banco antigo dá lugar ao novo, e a
   reserva fica pronta para a próxima contingência.

**Aceite da fase 6:** derrubar a principal no meio de uma venda e terminar a
venda na reserva sem duplicar; voltar sozinho só entre vendas; no modo B,
vender na reserva, religar a principal, conferir e ver as pendências
corretas.

---

## 10. Fase 7: frontend

| Programa | Telas novas ou mudadas |
|---|---|
| **GerentAll (gestão)** | Ramo e módulos, Unidades, cadastro de Produto ou Serviço, Resultado (DRE), Fluxo de caixa, Relatório por operador, Fechamentos (com reimpressão), Auditoria, Terminais (pareamento) e Conferência de contingência |
| **GerentAll PDV** | Tela de entrada por código (já existe, agora no programa próprio), faixa de API reserva, relatório de fechamento impresso e menu de configuração |

Contas a receber, Crédito do cliente, a forma Fiado e o recebimento de fiado
no caixa ficam para a 2.5.

### 10.1 Fase 7a feita: o programa GerentAll PDV (17/12/2026)

`lib/main_pdv.dart` (`flutter build linux -t lib/main_pdv.dart` compila) é o
programa só do caixa. O programa de gestão deixou de oferecer o botão do PDV
(`caixaNoApp: false`); os testes das telas do caixa ainda usam o caixa dentro
dele.

- **Pareamento (RN-6.1):** sem terminal guardado, abre a tela do código de 6
  números, com os endereços da API principal e da reserva. O token fica no
  armazenamento seguro do sistema (`flutter_secure_storage`: Secret Service
  no Linux, que precisa de `libsecret` e de um chaveiro rodando) e vai em
  toda requisição como `X-Terminal`, junto com `X-Versao-Pdv`.
- **Troca de API (RN-6.5, RN-6.7, RN-6.9):** o `ControladorDeApi` (Dart puro,
  relógio e sondagem de fora) olha `/health/ready` a cada 5 s, troca depois de
  2 falhas seguidas **se a reserva responde**, avisa a reserva
  (`/api/pdv/troca-de-api`) e volta só entre vendas, depois de 60 s seguidos
  de resposta. A troca de endereço **não desloga** o operador
  (`trocarEndereco`; `usarServidor` derrubava o login). Faixa amarela "Usando
  API reserva" no caixa e na entrada.
- **Chave de idempotência (RN-6.6):** `ChaveDeEnvio` guarda a chave da venda,
  da sangria e do suprimento **no PDV**, não no diálogo: reabrir o diálogo
  depois de uma resposta perdida reenvia com a mesma chave; mudar o conteúdo
  muda a chave; só o sucesso a apaga. Uma operação com chave que falha **sem
  resposta** (rede, tempo esgotado, 502/503/504) faz o controlador conferir se
  a API caiu e reenvia **uma vez** à outra, com a mesma chave. Erro de verdade
  (a API respondeu) não é reenviado, e sem chave não há reenvio.
- **Menu de configuração (Ctrl+G, 9.3):** pede o login e a senha de Gerente ou
  Admin **sem entrar** (`conferirGestor`: o operador do caixa continua
  logado). Mostra versão, terminal e caixa; endereços da principal e da
  reserva com **Testar** (tempo de resposta); página de teste da impressora;
  e "Registrar este computador de novo".
- **Fechamento:** pede a justificativa quando a diferença passa da tolerância
  e imprime o relatório de 40 colunas (`impressao`) na impressora do cupom.
- **Achado na 6b (corrigido aqui):** o portão da reserva barrava o login do
  operador pelo código (`/api/autenticacao/pdv`) e a consulta do cliente
  (`/api/pdv/cliente`, um POST que não grava). Um PDV reiniciado durante a
  contingência não conseguia entrar. As duas rotas passaram para a lista.
- **Teste de aceite com APIs e bancos de verdade**
  (`test/e2e_contingencia_test.dart`, pulado sem as variáveis `E2E_*`): a
  principal grava a venda e cai antes de a resposta chegar; o PDV reenvia à
  reserva com a mesma chave; a principal volta, a reserva exporta e a
  conferência reconhece a venda (`vendasJaExistiam: 1`, nenhuma venda 900000+
  na principal, zero pendências, cadeia de hash da auditoria íntegra).

**Atenção para o instalador (fase 8):** o plugin do armazenamento seguro
entra nos dois programas Linux (o de gestão também o carrega), então o pacote
precisa de `libsecret-1-0` (e `libjsoncpp`) no computador, e o PDV precisa de
um chaveiro rodando (GNOME Keyring ou KWallet, que o Linux Mint já traz). Para
compilar: `libsecret-1-dev`. **Não foi testado em execução** o Secret Service
real nem a janela do PDV (os testes usam o armazenamento em memória).

**Fica para depois:** "Procurar atualização" do PDV e a versão mínima na tela
(a API não expõe a mínima; ela só recusa a abertura do caixa) dependem do
pacote `pdv` assinado, da fase 8. Nome do binário, ícone, atalho e instalador
também são da fase 8. A **7b** (telas de gestão) está na seção 10.2.

### 10.2 Fase 7b feita: as telas de gestão (17/12/2026)

Tudo no programa **GerentAll** (gestão), sem mudar a API.

| Tela | Onde | Quem |
|---|---|---|
| Resultado do mês (DRE) | Relatórios, aba "Resultado do mês" | Gestão |
| Fluxo de caixa | Relatórios, aba "Fluxo de caixa" (30, 60 ou 90 dias, saldo informado, dia negativo e o que pesa) | Gestão |
| Operadores | Relatórios, aba "Operadores" (dia, semana ou mês) | Gestão |
| Fechamentos e 2ª via | Relatórios, aba "Fechamentos" (a via imprime e avisa se o conteúdo não bate com o hash) | Gestão |
| Ramo e módulos | Menu Sistema; trocar o ramo mostra antes o que liga e desliga; módulo com impedimento fica travado e mostra o motivo | Admin |
| Unidades | Menu Sistema (as do sistema não mudam; as da empresa têm sigla e casas decimais) | Admin |
| Terminais | Menu Sistema (código de 6 números que aparece uma vez; revogar pede confirmação) | Admin |
| Auditoria | Menu Sistema (filtros, páginas, detalhe e "Conferir a cadeia") | Admin |
| Contingência | Menu Sistema: pendências (Gestão resolve); salvar o pacote da reserva e conferir na principal (Admin) | Gestão e Admin |
| Produto ou serviço | Cadastro de produto: "Serviço" só aparece com o módulo ligado e esconde o estoque mínimo | Gestão |

**Decisões:**

- **A unidade deixou de ser enum no app.** A API manda só a sigla, e a empresa
  cria as dela. Uma sigla desconhecida continua com a sigla (antes caía em UN,
  e salvar o produto trocaria a unidade sem ninguém ver). O cadastro de
  produto lista as unidades ativas da API (mais a do próprio produto).
- **Itens novos do menu entram no fim**, com constantes nomeadas; os atalhos
  do Início dependem da posição.
- **A conferência da contingência leva o arquivo.** Na reserva, "Salvar pacote
  desta API" grava o JSON. Na principal, "Conferir pacote…" lê o arquivo, avisa
  que um backup vem antes e mostra o resultado. A API já ignora o que existe.
- **Operadores e Fechamentos mostram a mensagem da API** quando o módulo
  Frente de caixa está desligado; a aba não some.

**Fica para depois:** a conferência ainda não busca o pacote direto da reserva
(é pelo arquivo); "Procurar atualização" e a versão mínima do PDV, e tudo da
fase 8, continuam como na 7a.

Os padrões de tela da 1.0 continuam: no PDV, Enter confirma e Esc volta.

---

## 11. Fase 8: migração, documentação e publicação

- **Banco:** os scripts de atualização da 2.0 ficam em
  `database/mariadb/atualizacoes/` (o da fase 2 é o `2026-12-18_qualquer_negocio.sql`), todos idempotentes e testados num
  banco descartável com as duas situações (a estrutura da 1.0 e uma
  instalação nova). Na migração:
  - todos os produtos viram `PRODUTO`;
  - o ramo começa em "Mercado ou mercearia";
  - os módulos começam ligados, como na 1.0.
- **Quem atualiza da 1.0** vê o sistema exatamente como antes. As novidades
  ficam disponíveis, sem surpresa.
- **Documentação:** README, estudo de caso, `CHANGELOG.md` e manual do PDV.
- **Publicação:** só depois da confirmação. A tag `v2.0.0` gera a Release com
  os pacotes assinados (`api`, `app` e `pdv`) e o zip completo (11.1). A 1.0
  ganha a mesma Release com o zip dela, montado da tag `v1.0.0`.

### 11.1 Distribuição para Linux (feita)

**Objetivo:** quem tem um computador com Linux baixa um zip no GitHub, roda
`./instalar.sh` e o sistema fica pronto, sem saber o que é .NET ou MariaDB.

**O que vai na Release de cada versão**

| Arquivo | Para quê |
|---|---|
| `gerentall-<v>-linux-x64.zip` | Instalar do zero ou por cima (novo) |
| `gerentall-api/app/sistema-<v>….tar.gz` | Atualização pelo botão do programa |
| `manifesto.json` + `.sig` | Versões, tamanhos e SHA-256 de tudo, **inclusive do zip**, assinados |
| `gerentall-<v>-linux-x64.zip.sha256` | Conferência rápida |
| `certificados-icp-brasil.txt` | Origem, data e SHA-256 dos certificados do ITI que foram no zip |

**Dentro do zip:** `api/` (com o .NET junto), `programa/`, `banco/`
(`01_estrutura.sql` e `atualizacoes/`), `certificados-icp-brasil/`,
`instalar.sh`, `desinstalar.sh`, `atualizador.sh`, `iniciar-api.sh`,
`LEIA-ME.txt`, `LICENSE`, `NOTICE` e `VERSAO`. Na 2.0 entra também `pdv/` (fase 6).

**Regras**

- **RN-8.1:** a API vai *self-contained*: o cliente não instala o .NET.
- **RN-8.2:** o programa é montado no Ubuntu 22.04 (runner `ubuntu-22.04`):
  ele liga na glibc de quem monta, e o mais alto que ele pede é a 2.34. Assim
  o mesmo zip roda do Mint 21 / Ubuntu 22.04 em diante.
- **RN-8.3:** o instalador roda como o usuário (recusa root) e pede o sudo só
  para pacotes e para o root do MariaDB, pelo socket. Ele reconhece a família da
  distribuição pelo `/etc/os-release` (`apt`, `dnf`, `zypper` ou `pacman`) e
  escolhe os nomes que mudam entre versões (`libgtk-3-0t64`, `libicuNN`).
- **RN-8.4:** o banco usa o tipo UUID (MariaDB 10.7+); o mínimo aceito é a 10.11.
  Distribuição com MariaDB mais velho (Mint 21, Ubuntu 22.04, Zorin 17: 10.6)
  recebe o repositório oficial do MariaDB 11.4 LTS. A chave entra no keyring
  só se a impressão digital for `177F 4010 FE56 CA33 3630 0305 F165 6F24 C74C D1D8`,
  e só ela entra.
- **RN-8.5:** banco novo: `01_estrutura.sql`. Banco que já existe: backup
  (`mariadb-dump`) e só os scripts que faltam em `atualizacao_banco`. O
  instalador nunca apaga um banco.
- **RN-8.6:** as senhas do banco (conta da API só com SELECT, INSERT, UPDATE,
  DELETE e EXECUTE; conta de migração), a chave do JWT e a senha do primeiro
  administrador são geradas na hora. Elas ficam só em `~/.config/gerentall`
  (700/600). A senha do administrador aparece uma vez na tela e sai do
  `api.env` assim que a API responde.
- **RN-8.7:** o serviço chama o `iniciar-api.sh`, que acha a API instalada:
  `GerentAll.Api` ou `Mercadinho.Api`, com ou sem o .NET junto. Atualizar, ou
  voltar para a versão anterior quando a atualização falha, não mexe no
  serviço. Instalações antigas passam a usá-lo na primeira atualização.
- **RN-8.8:** a API sobe com o computador (`loginctl enable-linger`), mesmo
  antes do login, porque o celular e os outros caixas dependem dela.
- **RN-8.9:** o desinstalador tira o programa e mantém o banco e a
  configuração. `--apagar-banco` exige digitar APAGAR e faz backup antes.
- **RN-8.10 (correções do .NET):** com o .NET dentro do zip, as correções de
  segurança dele não chegam pelo apt. A cada patch do .NET 10 sai uma versão
  de correção do GerentAll (ex.: 2.0.1), que chega pelo botão
  "Procurar atualizações". Conferir uma vez por mês (a Microsoft publica na
  segunda terça-feira).
- **RN-8.11:** os certificados das ACs vêm do pacote oficial do ITI, baixado
  na montagem. O hash não dá para fixar porque o ITI atualiza o pacote; ele
  fica registrado em `certificados-icp-brasil.txt` na Release.

**Compatibilidade**

| Sistema | Situação |
|---|---|
| Linux Mint 21+, Ubuntu 22.04+, Zorin 17+, Pop!_OS 22.04+, elementary 7+ | Suportado (**testado no Ubuntu 22.04**, base do Mint 21) |
| Debian 12+ | Suportado (MariaDB 10.11 do próprio Debian) |
| Fedora 40+, openSUSE, Arch | Suportado pelo instalador; falta testar |
| 32 bits, ARM (Raspberry Pi) | Não suportado |

**Testes feitos (Ubuntu 22.04.5 limpo, isolado, usuário comum com sudo)**

1. Instalação da 2.0 do zero: pacotes (MariaDB 11.4 do repositório oficial,
   GTK, ICU 70), banco, contas, API saudável, login da administradora,
   `api/modulos`, `api/unidades`, nenhuma biblioteca faltando no programa.
2. Desinstalação com `--tudo`: backup, banco e contas apagados.
3. 1.0 instalada, com produto cadastrado; depois a 2.0 por cima: backup, só o
   script novo, produto mantido (tipo Produto), mesma senha, `api.anterior` com
   a 1.0.
4. A chave do MariaDB exportada só pela impressão digital, aceita pelo apt.

Falta testar numa máquina com systemd de verdade (serviço do usuário, linger
e atalho no menu) e abrir o programa com tela; fica para a VM com Mint antes
da publicação.

**Conferir o download:** README, seção "Conferir o download".

---

## 12. Fora do escopo da 2.0

- Modo offline no PDV (D1).
- Fiado e contas a receber: vão para a **2.5** (seção 6).
- Grade de tamanho e cor para confecção.
- Comandas e mesas para restaurante.
- Várias lojas ou filiais num só banco.
- Integração com maquininha (TEF) e emissão de NFC-e pelo PDV.

---

## 13. Riscos

| Risco | Como mitigar |
|---|---|
| A renomeação quebrar instalações 1.x | Atualizador compatível com as duas DLLs (feito e testado) |
| Divergência no modo B | Idempotência, numeração própria, cadastros congelados, pendências e backup antes de conferir |
| Fiado virar dívida esquecida (2.5) | Limite, suspensão automática, módulo que não desliga com saldo em aberto |
| Relatório de fechamento contestado | Fotografia com hash, reimpressão marcada como 2ª via |
| Auditoria adulterada | Tabela só de inclusão, com gatilhos e cadeia de hash |
| Excesso de opções assustar o pequeno comerciante | O ramo escolhe os padrões e as opções avançadas ficam recolhidas |
| Zip trocado no caminho | O hash do zip vai no manifesto assinado; o README ensina a conferir |
| .NET embutido ficar sem correção | RN-8.10: versão de correção a cada patch do .NET 10 |
| Distribuição com MariaDB velho | RN-8.4: repositório oficial com a chave fixada |
| Programa não abrir em Linux mais velho | RN-8.2: montado no Ubuntu 22.04 |
