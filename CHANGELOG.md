# Histórico de versões

O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/) e
as versões seguem o [versionamento semântico](https://semver.org/lang/pt-BR/).

## [2.0.0] - em preparação

A 2.0 deixa o GerentAll de ser só "de mercadinho" e separa o caixa do resto.
Quem atualiza da 1.0 vê o sistema como antes: todos os produtos continuam como
produto, o ramo começa em "Mercado ou mercearia" e os módulos continuam ligados.

### Novo

- **GerentAll PDV:** programa só do caixa, separado do programa de gestão.
  Entra com o código do operador, registra o computador com um código de 6
  números gerado pelo Admin (Terminais) e guarda o registro no chaveiro do
  sistema. Manual: [docs/MANUAL_DO_PDV.md](docs/MANUAL_DO_PDV.md).
- **API reserva:** se a API principal não responde, o PDV troca para a reserva
  sozinho (faixa amarela "Usando API reserva") e volta só entre vendas, depois
  de 60 segundos de principal estável. Cada venda, sangria e suprimento leva uma
  chave de idempotência, então nada duplica quando a resposta se perde.
- **Reserva com banco próprio (contingência):** cobre a queda do servidor
  inteiro. A principal gera uma cópia do banco a cada hora e a reserva a
  restaura. Durante a queda a reserva aceita só as operações de caixa e numera
  as vendas a partir de 900.000. Na volta, o conferidor importa o que a reserva
  vendeu pela chave de idempotência e abre pendências para o que não bateu
  (estoque, preço, número repetido, pacote adulterado). Guia:
  [docs/API_RESERVA.md](docs/API_RESERVA.md).
- **Qualquer negócio:** ramo do negócio (mercado, loja, oficina, salão,
  serviços...) com módulos que ligam e desligam, unidades de medida
  configuráveis e cadastro de **produto ou serviço**.
- **Resultado (DRE gerencial)**, **fluxo de caixa** com projeção, **relatório
  por operador** (dia, semana e mês) e **fechamentos de caixa** com 2ª via.
- **Auditoria** com cadeia de hash: cada registro guarda o hash do anterior, e
  a tela confere se a sequência continua inteira.
- **Telas de gestão novas:** Empresa e módulos, Unidades, Terminais,
  Auditoria, Contingência (exportar, conferir e resolver pendências),
  Resultado, Fluxo de caixa, Operadores e Fechamentos.
- **Instalação:** o zip traz o PDV (`instalar-pdv.sh` para computadores só de
  caixa), a instalação da reserva (`instalar-reserva.sh`), a cópia horária do
  banco (`exportar-replica.sh` e `sincronizar-reserva.sh`) e a conferência da
  volta (`conferir-contingencia.sh`). A Release publica também o pacote `pdv`.

### Mudou

- O programa de gestão deixou de oferecer o botão do PDV: o caixa é o GerentAll
  PDV.
- A unidade de medida deixou de ser uma lista fixa: vem do cadastro de Unidades.
- Os dois programas Linux passam a precisar de `libsecret-1-0` e de um
  chaveiro rodando (o instalador cuida disso).
- O nome do programa nas janelas é "GerentAll" e "GerentAll PDV".

### Banco

Os scripts de `database/mariadb/atualizacoes/` do `2026-12-18` ao `2026-12-22`
são idempotentes. Testados num MariaDB descartável: uma 1.0 atualizada (duas
vezes seguidas) fica com a mesma estrutura de uma instalação nova (927 itens
comparados entre colunas, índices, gatilhos, rotinas, views e restrições).

### Limites conhecidos

- A **NFC-e** ainda não é emitida; o **fiado** fica para a 2.5.
- O PDV não se atualiza pelo botão: para atualizar, rode o `instalar-pdv.sh` do
  zip novo (o registro do terminal e os endereços ficam). O programa de gestão
  e a API continuam com o botão "Procurar atualizações".
- Na reserva com banco próprio, terminal revogado depois da última cópia ainda
  funciona lá, e terminal pareado depois dela recebe 403, até a próxima cópia.
- **Ainda não testado em máquina real:** o serviço do systemd e o chaveiro
  (Secret Service) numa sessão limpa, o PDV em um Linux Mint 21 de verdade e a
  janela do PDV com a impressora térmica.
- O arquivo do pacote de contingência exportado pela tela tem todas as vendas
  da queda, sem criptografia: guarde-o como guardaria um backup.

## [1.0.0]

Primeira versão estável: cadastros, estoque por lote e validade, NF-e por XML,
contas a pagar, relatórios, coletor de celular, backup do banco, instalador e
atualização pelo botão, e a primeira versão do PDV dentro do programa.
Veja a [Release v1.0.0](https://github.com/Vinicius-RVillela/GerentAll/releases/tag/v1.0.0).
