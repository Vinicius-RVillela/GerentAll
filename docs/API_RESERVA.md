# API reserva e contingência

O GerentAll tem dois modos de reserva. O caixa (GerentAll PDV) troca de um para
o outro sozinho.

| Modo | Para que serve | Banco | Conferência na volta |
|---|---|---|---|
| **A: mesmo banco** | A API cai (processo ou computador), o banco continua no ar | O mesmo da principal | Não precisa: o banco é um só |
| **B: banco próprio** | O servidor inteiro cai (API e banco) | Uma cópia do banco da principal, atualizada a cada hora | Sim, pela conferência |

Em qualquer modo, as duas APIs usam a **mesma `Jwt__Chave`**. Sem isso, o login
do operador feito numa não vale na outra e o PDV cairia na tela de entrada
a cada troca.

## Modo A: segunda API no mesmo banco

Instale o GerentAll em outro computador com `./instalar.sh` e aponte a
`ConnectionStrings__Default` do `~/.config/gerentall/api.env` para o MariaDB da
principal (o MariaDB precisa aceitar conexão da rede, com o usuário
`gerentall_app` liberado para o endereço da reserva). Copie a `Jwt__Chave`
da principal para o `api.env` da reserva. No PDV, informe o endereço da reserva
na tela do código ou em Ctrl+G.

## Modo B: reserva com banco próprio

### Instalar

No computador da reserva, com o zip descompactado e a principal já na 2.0:

```bash
./instalar-reserva.sh usuario@computador-da-principal
```

O script:

1. confere o SSH por chave até a principal (se faltar a autorização, ele mostra
   o `ssh-copy-id` que você precisa rodar);
2. roda o `instalar.sh` (MariaDB, API e serviço);
3. copia a `Jwt__Chave` da principal e liga `Reserva__BancoProprio`;
4. agenda, **na principal**, a cópia horária do banco (`exportar-replica.sh`,
   timer `gerentall-replica`) e, **na reserva**, a busca dessa cópia
   (`sincronizar-reserva.sh`, timer `gerentall-sincronizar-reserva`, 10 minutos
   depois de cada hora);
5. faz a primeira cópia.

Os usuários e senhas da reserva são os da principal (vêm na cópia). A senha do
primeiro acesso que o instalador mostra no meio do caminho não vale, porque o
banco é substituído pelo da principal.

Depois, informe o endereço da reserva no PDV (Ctrl+G, ou na tela do código).

### O que a reserva faz durante a queda

- Aceita login, abrir e fechar caixa, vender, sangria, suprimento, autorização
  de desconto e a troca de API. Todo o resto que grava (cadastros, preços,
  ajustes) volta 409 "API reserva em contingência".
- Vende, sangra e supre só com **chave de idempotência**.
- Numera as vendas a partir de **900.000**, para não colidir com a principal.
- Continua o turno que estava aberto na última cópia. Terminal pareado depois
  da última cópia recebe 403 na reserva; terminal revogado depois dela ainda
  funciona lá. Nos dois casos, a próxima cópia acerta.
- A primeira operação de caixa depois do login marca o início da contingência
  (auditoria `CONTINGENCIA_INICIADA`).

**A cópia não é trocada enquanto há contingência.** O `sincronizar-reserva.sh`
confere a tabela `contingencia` do banco da reserva; se há uma linha, ele recusa
(saída 3) para não apagar vendas que a principal ainda não conferiu. Ele
confere de novo depois de parar a API, para fechar a janela em que uma venda
entra enquanto a cópia é baixada.

### Quando a principal volta

Na máquina da **reserva**:

```bash
~/.local/share/gerentall/conferir-contingencia.sh
```

Ele pede o e-mail e a senha de um Admin e:

1. exporta o pacote da reserva (`GET /api/contingencia/exportacao`) e guarda
   uma cópia em `~/.local/share/gerentall/replica/pacotes/`;
2. manda o pacote para a principal conferir (`POST /api/contingencia/conferir`)
   por SSH. A principal faz um **backup dela mesma antes** (o ponto de retorno
   se algo der errado) e importa pela chave de idempotência: o que já existe é
   ignorado, então rodar de novo com o mesmo pacote não duplica nada;
3. mostra o resultado (vendas importadas, já existentes, recusadas, sangrias,
   suprimentos, turnos fechados e pendências);
4. pergunta se pode trocar a réplica da reserva por uma cópia nova da principal
   (`sincronizar-reserva.sh --apos-conferencia`).

Também dá para fazer o mesmo pelo programa de gestão, na tela **Contingência**
(exportar para um arquivo, conferir e resolver pendências).

### Pendências

O conferidor **não sobrescreve nada em silêncio**. O que não bate vira
pendência, que o Admin ou o Gerente resolve na tela Contingência:

| Situação | O que o conferidor faz |
|---|---|
| Venda nova na reserva | Importa, com o número da contingência |
| Estoque ficaria negativo na principal | Importa a venda e abre pendência de ajuste de estoque |
| Preço diferente entre os bancos | Mantém o preço praticado (o que o cliente pagou) e registra |
| Número de venda repetido | Importa com número normal e registra |
| Mesma chave com conteúdo diferente | **Não importa** e abre pendência crítica (uma só, mesmo se conferir de novo) |
| Fechamento do caixa recusado | Abre pendência `FECHAMENTO_NA_RESERVA` |

Turno aberto na reserva e desconhecido da principal trava a conferência (409):
feche o caixa na reserva primeiro.

## Segurança

- A cópia do banco tem os dados da loja. A pasta `replica/` fica com permissão
  700 e a busca vai por SSH com chave, com `StrictHostKeyChecking=yes` (a
  identidade da principal é gravada na primeira conexão do instalador).
- O pacote da contingência guarda todas as vendas da queda. Fica em
  `replica/pacotes/` (pasta 700, arquivos 600) e só os 5 últimos são mantidos.
  Trate como um backup.
- A senha do Admin é digitada na hora e segue só por variável de ambiente e
  entrada padrão (do `curl` e do SSH). Nem ela nem os tokens aparecem na linha de
  comando de nenhum processo.
- **A reserva guarda uma chave SSH sem senha que dá shell no usuário da
  principal**, o mesmo que tem o `api.env` e o `migracao.cnf`. Quem invadir a
  reserva alcança a principal. Proteja a reserva como protege a principal, e, se
  quiser mais, restrinja a chave no `authorized_keys` da principal com
  `command="..."`.
- A reserva tem a mesma `Jwt__Chave` da principal (precisa ser assim para o login
  valer nas duas): comprometer uma permite forjar login na outra.
- O SHA-256 da cópia do banco vem pelo mesmo canal SSH do arquivo, então
  detecta cópia corrompida, não adulterada; a autenticidade é a do SSH. A
  restauração roda o SQL da cópia com a conta de migração (todos os privilégios
  em `gerentall`).
- A cópia do banco e os pacotes têm dados pessoais e hashes de senha: entram
  no inventário de dados (LGPD) como backups.

## Desinstalar

`desinstalar.sh` tira o serviço da API, os timers da reserva e o atalho. Na
principal, `~/.local/share/gerentall/exportar-replica.sh --desagendar` para a
cópia horária.
