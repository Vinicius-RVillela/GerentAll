# GerentAll 2.5: plano técnico

> **Situação (24/12/2026):** itens 1 a 5 feitos. O botão de atualizar (parte do item 2, no Windows, e item 5,
> no PDV) passa no CI do GitHub, mas o clique no programa e o pedido de permissão do Windows só dão para testar
> num computador de verdade. Os opcionais 6 e 7 não foram começados. Falta repetir o teste no Windows 11 com o
> código atual e fazer o roteiro no Windows 10. A versão estável continua a
> [2.0.0](https://github.com/Vinicius-RVillela/GerentAll/releases/tag/v2.0.0).
> A 2.5 só será publicada (tag `v2.5.0`) depois da confirmação do autor e do roteiro
> de testes em Windows real (seção 6).

## Sumário

1. [Objetivo](#1-objetivo)
2. [Escopo](#2-escopo)
3. [Decisões tomadas](#3-decisões-tomadas)
4. [Windows 10 e 11](#4-windows-10-e-11)
5. [Fiado e contas a receber](#5-fiado-e-contas-a-receber)
6. [Como testar sem ter o Windows aqui](#6-como-testar-sem-ter-o-windows-aqui)
7. [Ordem de trabalho](#7-ordem-de-trabalho)
8. [Fora do escopo](#8-fora-do-escopo)
9. [Riscos](#9-riscos)

---

## 1. Objetivo

A 2.0 deixou o GerentAll pronto para qualquer pequeno negócio, mas só para quem roda Linux. A
2.5 faz duas coisas:

1. **Roda no Windows 10 e no Windows 11**, tanto os programas (gestão e PDV) quanto o
   servidor (API e banco).
2. **Entrega o fiado e as contas a receber**, que o plano da 2.0 já descrevia e deixou
   para esta versão.

Quem já usa a 2.0 em Linux atualiza como sempre e não precisa mudar nada.

## 2. Escopo

| # | Item | Tamanho |
|---|---|---|
| 1 | Programas de gestão e PDV compilados e testados no Windows (CI em `windows-latest`) | M |
| 2 | Instalador para Windows (programa e PDV), com atualização pelo botão | G |
| 3 | Servidor no Windows: API como serviço, MariaDB e backup | G |
| 4 | Fiado e contas a receber | G |
| 5 | Atualizar o PDV pelo botão (Linux e Windows) | M |
| 6 | Cupom ESC/POS para impressora térmica | M |
| 7 | Relatórios em PDF e dados de demonstração | M |

Os itens 6 e 7 só entram se sobrar tempo; os cinco primeiros são o que define a 2.5.

## 3. Decisões tomadas

| # | Assunto | Decisão | Motivo |
|---|---|---|---|
| D1 | Sistemas suportados | **Windows 10 (22H2) e Windows 11, 64 bits**. A versão mínima exata é conferida na documentação do Flutter 3.47 e do .NET 10 antes de ir para o README | Não prometer o que não foi verificado |
| D2 | Servidor | **Linux continua sendo o servidor recomendado.** O servidor e a API foram pensados para um sistema servidor Linux; no Windows funcionam, e o README e o manual dizem isso com todas as letras | Foi onde a 2.0 foi projetada e testada |
| D3 | API reserva e contingência | **Só Linux.** Dependem de SSH, bash e cron. O PDV no Windows fala normalmente com a API principal e com uma reserva que esteja num Linux | Reescrever tudo em PowerShell dobraria o risco |
| D4 | Formato do instalador | Primeiro um zip com `instalar.ps1`; depois, se der, um `.exe` com Inno Setup | O zip com script é testável no CI; o `.exe` é mais amigável |
| D5 | Banco no Windows | MariaDB oficial, versão fixada e **SHA-256 conferido** antes de instalar | Mesma regra da RN-8.4 da 2.0 |
| D6 | Fiado | Como a seção 6 do [plano da 2.0](PLANO_VERSAO_2.md#6-fase-3-contas-a-receber-e-fiado-vai-para-a-25) | Já estava decidido e escrito |
| D7 | Assinatura de código | **Sem certificado pago.** O Windows mostra o aviso do SmartScreen na primeira execução | Custa por ano; o manifesto continua assinado e o zip tem SHA-256 |

## 4. Windows 10 e 11

### 4.1 O que já existe

- Projeto Flutter com a pasta `windows/`.
- API em .NET, com tratamento de Windows em backup, permissões de arquivo e certificado
  da rede da loja.
- Impressão no Windows por `notepad /p` e `chmod` ignorado.

### 4.2 O que falta

| Área | Hoje (Linux) | No Windows |
|---|---|---|
| Programas | `flutter build linux` | `flutter build windows` no CI (`windows-latest`) |
| Instalação | `instalar.sh`, systemd | `instalar.ps1`, serviço do Windows |
| API como serviço | systemd | `Microsoft.Extensions.Hosting.WindowsServices` e `sc.exe` |
| Banco | repositório oficial do MariaDB por `apt`, `dnf` etc. | MSI oficial, conferido por SHA-256 |
| Pasta de dados e segredos | `~/.config/gerentall`, `chmod 600` | `%ProgramData%\GerentAll`, com permissão só para o serviço e os administradores |
| Atualização | `atualizador.sh` | `atualizador.ps1`: para o serviço, troca as pastas, sobe e **volta atrás se falhar**. O Windows não deixa trocar um `.exe` em uso |
| Backup | `mariadb-dump` | o mesmo, achado na pasta do MariaDB |
| Pacote | `linux-x64` | `win-x64` (API publicada para Windows e programas compilados no CI) |
| Impressora | `lp` | `notepad /p` agora; ESC/POS no item 6 |
| Cópia horária da reserva | bash, SSH, cron | **fora do escopo** (D3) |

### 4.3 Regras

- **RN-W1:** o zip de Windows se chama `gerentall-<versão>-win-x64.zip` e entra no mesmo
  manifesto assinado, com o hash, como o de Linux.
- **RN-W2:** os segredos (chave do JWT, senha do banco) ficam fora da pasta do programa e
  só os administradores e o serviço leem. O script confere isso depois de gravar.
- **RN-W3:** o serviço do Windows roda com uma conta própria de serviço, nunca como
  administrador.
- **RN-W4:** a atualização guarda a versão anterior e volta para ela se o serviço não
  responder no tempo combinado, como o atualizador do Linux.
- **RN-W5:** instalar ou atualizar no Windows nunca apaga o banco nem os backups.
- **RN-W6:** o README, o manual e a tela de instalação informam que o servidor e a API
  foram pensados para sistema servidor Linux, e dizem o que muda no Windows (D2 e D3).

## 5. Fiado e contas a receber

O desenho completo está na seção 6 do plano da 2.0 (dados, regras do PDV, recebimento,
suspensão automática e interação com os relatórios). Na 2.5:

- o módulo `FIADO` deixa de ser escondido e passa a poder ser ligado;
- o PDV ganha a forma de pagamento Fiado, com cliente identificado e limite;
- o recebimento (total ou parcial, com multa e juros) fica no programa de gestão;
- a DRE e o fluxo de caixa ganham as linhas de fiado concedido e recebido;
- o conferidor da contingência passa a abrir pendência para fiado acima do limite.

Como mexe com dinheiro, vem com teste de concorrência (duas vendas no fiado ao mesmo tempo
não passam do limite) e só liga depois que tudo passar.

## 6. Como testar sem ter o Windows aqui

O desenvolvimento acontece numa máquina Linux. Por isso:

1. **CI no Windows:** o GitHub Actions compila os programas, roda `flutter analyze` e os
   testes do Flutter em `windows-latest`, e roda os testes do .NET lá também.
2. **Roteiro de teste em Windows real:** um arquivo `docs/ROTEIRO_DE_TESTE_WINDOWS.md`, com
   o passo a passo para instalar, vender, imprimir, atualizar, voltar atrás e desinstalar,
   que o autor executa num Windows 10 e num Windows 11.
3. **Versão candidata:** até o roteiro passar nas duas versões, a Release sai marcada como
   pré-lançamento (`v2.5.0-rc.1`).

O que o CI não consegue provar: instalar o serviço de verdade, o chaveiro do Windows, a
impressora e o MariaDB instalado. Esses ficam no roteiro.

## 7. Ordem de trabalho

1. Plano (este documento).
2. CI no Windows: primeiro build verde, depois testes.
3. Fiado (independe do Windows).
4. Instalador e atualizador para Windows.
5. Servidor no Windows.
6. PDV pelo botão, ESC/POS, PDF e dados de demonstração.
7. Documentação, roteiro de teste e Release candidata.

## 8. Fora do escopo

- API reserva, cópia horária e conferidor da contingência no Windows (D3).
- NFC-e, TEF (maquininha) e consulta à SEFAZ.
- iOS e macOS.
- Comandas, mesas, grade de tamanho e cor, várias filiais.
- Modo offline do PDV.

## 9. Riscos

| Risco | Como mitigar |
|---|---|
| Não existir Windows para testar aqui | CI em `windows-latest`, roteiro de teste e versão candidata (seção 6) |
| Aviso do SmartScreen assustar o usuário | Documentar o clique em "Mais informações", manter manifesto assinado e SHA-256 |
| Atualização no Windows deixar o sistema fora do ar | Guardar a versão anterior e voltar atrás sozinho (RN-W4) |
| MariaDB do Windows instalado errado | Versão e hash fixados, e o script confere o serviço antes de seguir |
| Segredos legíveis por qualquer usuário do Windows | Permissão só para o serviço e administradores, conferida pelo script (RN-W2) |
| Fiado virar dívida esquecida | Limite, suspensão automática e módulo que não desliga com saldo em aberto |
| Prometer suporte ao Windows 10 que o Flutter ou o .NET não dão | Conferir a versão mínima na documentação antes de escrever no README (D1) |
