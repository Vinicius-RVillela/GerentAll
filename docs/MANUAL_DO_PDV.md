# Manual do GerentAll PDV

O **GerentAll PDV** é o programa do caixa. Ele faz só a venda: abrir o caixa,
passar os produtos, receber, sangria, suprimento e fechar. Cadastros,
relatórios e configurações ficam no programa de gestão (GerentAll).

Serve para quem opera o caixa (Operador) e para quem instala e cadastra os
computadores (Admin).

## 1. Instalar

**No mesmo computador do servidor:** o `./instalar.sh` do zip já instala o PDV
e cria o atalho "GerentAll PDV" no menu.

**Num computador só de caixa:** descompacte o mesmo zip e rode:

```bash
./instalar-pdv.sh
```

O instalador pede a senha (sudo) só para instalar o que falta: GTK e o
chaveiro do sistema (gnome-keyring e libsecret). Depois copia o programa para
`~/.local/share/gerentall-pdv` e cria o atalho. Para atualizar, use o botão da
configuração (seção 5) ou rode o `instalar-pdv.sh` do zip novo. Para desinstalar:
`~/.local/share/gerentall-pdv/instalar-pdv.sh --desinstalar`.

Precisa de Linux de 64 bits (Mint 21+, Ubuntu 22.04+ e derivados, Debian 12+,
Fedora 40+, openSUSE ou Arch).

## 2. Registrar o computador (primeira vez)

Cada computador de caixa é registrado como um **terminal**, para a API saber
quem está vendendo e poder bloquear um computador perdido.

1. No programa de gestão, o Admin abre **Terminais** e clica em **Registrar
   computador**, dá um nome ao computador (por exemplo, Caixa 1) e clica em **Gerar
   código**. Aparece um código de 6 números, válido por 10 minutos e de uso
   único.
2. No PDV, digite o endereço da **API principal** (por exemplo
   `https://192.168.0.10:5281`) e, se houver, o da **API reserva**. Em rede
   aberta o PDV só aceita `https`; `http` vale só para o próprio computador.
3. Digite o código e confirme. O PDV guarda o registro no chaveiro do sistema.

Se o chaveiro não estiver rodando, o PDV avisa na abertura, antes de gastar o
código. Saia da sessão do Linux e entre de novo (o chaveiro sobe junto com a
sessão); se continuar, `sudo apt install gnome-keyring libsecret-1-0` e entre de
novo.

Para tirar um computador de uso, o Admin **revoga** o terminal na tela
Terminais. O PDV volta sozinho para a tela do código.

## 3. Dia a dia do caixa

Em todo o caixa: **Enter confirma (sim) e Esc volta (não)**.

1. **Entrar:** digite o código do operador (até 4 números) e Enter.
2. **Abrir o caixa:** informe o troco inicial. Se já houver um turno aberto
   neste caixa, o PDV continua nele.
3. **Vender:** passe o leitor de código de barras (ou digite o código e Enter).
   `3*código` multiplica a quantidade; produto por peso (KG) pede o peso.
4. **Cliente:** o PDV pergunta se o cliente tem código (Enter digita o código,
   Esc busca pelo CPF). O desconto do cliente entra sozinho.
5. **Receber:** dinheiro, Pix, débito, crédito ou vale, em mais de uma forma se
   preciso. O troco aparece na tela.
6. **Cupom:** sai um comprovante não fiscal na impressora padrão. A NFC-e ainda
   não é emitida.

### Teclas

| Tecla | Faz |
|---|---|
| F1 | Mostra todas as teclas |
| F7 | Desconto no item (R$ ou %), com o login e a senha de um Gerente ou Admin |
| Ctrl+D | Desconto na venda toda, também com a senha do gerente |
| Ctrl+S | Sangria: tirar dinheiro da gaveta (valor e motivo) |
| Ctrl+U | Suprimento: reforço de troco (valor e motivo) |
| Ctrl+O | Põe a venda em espera; com o caixa livre, retoma |
| Ctrl+L | Conferência para o cliente, em letra grande |
| Ctrl+R | Reimprime o cupom de uma venda pelo número |
| Ctrl+G | Configuração (pede a senha de Gerente ou Admin; o operador continua logado) |
| F12 | Fecha o caixa com a contagem da gaveta |

**Devolução de cliente em dinheiro** é registrada na gestão (Clientes > Devoluções) e já sai do seu caixa como
sangria, com o número da venda no motivo. Entregue o dinheiro, mas **não lance outra sangria**.

### Fechar o caixa

F12, conte a gaveta e informe o valor. Se a diferença passar da tolerância, o
PDV pede uma justificativa. No fim sai o relatório de fechamento (40 colunas,
para impressora térmica). Quem fechou ou abriu o turno e a gestão podem pedir a
2ª via depois, na tela Fechamentos do programa de gestão.

### Fiado (a prazo)

Identifique o cliente (F4), vá ao pagamento (F10) e escolha **Fiado (F)**. O
caixa mostra "Fiado disponível" do cliente; o valor vira conta a receber com o
vencimento do prazo dele. Dá para dividir: parte em dinheiro, parte no fiado. Se
o valor passa do limite, o gerente digita login e senha (Enter autoriza, Esc
volta). Cliente sem fiado liberado, bloqueado ou suspenso por conta vencida não
compra no fiado. Na API reserva (contingência) o fiado não funciona. Receber o
fiado é na tela **Contas a receber** da gestão.

## 4. Quando a API principal cai

O PDV olha a saúde da API a cada 5 segundos. Se ela falhar 2 vezes seguidas e
houver uma reserva respondendo, ele troca sozinho e mostra a faixa amarela
**"Usando API reserva"**. O operador continua logado e a venda em andamento não
se perde: se a queda pegou uma venda no meio do envio, o PDV reenvia à reserva
com a mesma chave e a venda nunca fica duplicada.

A volta para a principal acontece só entre vendas, depois de 60 segundos
seguidos de resposta boa. Toda troca fica registrada na auditoria.

Se a reserva tem **banco próprio** (cobre a queda do servidor inteiro), ela só
aceita operações de caixa (abrir, vender, sangria, suprimento e fechar). Cadastro
e preço ficam congelados até a principal voltar, e as vendas ganham número a
partir de 900.000. Quando a principal volta, o Admin faz a conferência
(veja [API_RESERVA.md](API_RESERVA.md)).

## 5. Configuração do PDV (Ctrl+G)

Pede o login e a senha de um Gerente ou Admin e mostra:

- versão do programa, nome do terminal e número do caixa;
- endereços da principal e da reserva, cada um com **Testar** (mostra o tempo de
  resposta);
- **página de teste** da impressora;
- **Procurar atualização**: se houver versão nova, **Baixar e instalar**. Só com
  o caixa fechado. O PDV baixa pelo servidor da loja (atualize o servidor
  primeiro), confere a assinatura, fecha e abre de novo; a versão anterior fica
  na pasta ao lado, com `.anterior` no nome. O que aconteceu fica em
  `~/.cache/gerentall-pdv-atualizador.log` (Linux). No computador Windows que é
  o próprio servidor, o PDV é atualizado junto com o servidor;
- **Registrar este computador de novo**, para trocar de terminal (gera uma nova
  tela de código).

## 6. Problemas comuns

| O que aparece | O que fazer |
|---|---|
| "Chaveiro do sistema indisponível" | Saia da sessão do Linux e entre de novo; se continuar, `sudo apt install gnome-keyring libsecret-1-0` |
| "Terminal revogado" ou volta para a tela do código | O Admin revogou o terminal: gere outro código em Terminais |
| 403 na reserva logo depois de registrar o computador | A reserva ainda não recebeu a cópia do banco com este terminal; espera a próxima cópia (a cada hora) |
| "Esta versão do PDV ... é mais antiga que a mínima exigida" | Ctrl+G > **Procurar atualização** (ou o instalador do zip novo) |
| Faixa amarela que não some | A principal ainda não ficou 60 s estável; veja o servidor |
| O cupom não sai | Confira a impressora padrão do Linux e use a página de teste (Ctrl+G) |
