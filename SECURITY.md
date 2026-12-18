# Política de segurança

## Como avisar de uma falha

Se você achou uma falha de segurança no GerentAll, **não abra uma issue pública**. Use o
[aviso privado de vulnerabilidade](https://github.com/Vinicius-RVillela/GerentAll/security/advisories/new)
do GitHub (aba Security, "Report a vulnerability"). Descreva o que encontrou, como
reproduzir e o que dá para fazer com isso. Nada do que for relatado de boa-fé será usado
contra você.

## Versões que recebem correção

| Versão | Correções |
|---|---|
| 2.0.x | Sim |
| 1.0.x | Só falhas graves |

## O que o projeto já faz

- Atualizações com manifesto assinado (a chave pública fica no repositório; a privada, nunca).
- Segredos fora do Git: senhas e chave do JWT ficam em `~/.config/gerentall`, com permissão 600.
- Auditoria com cadeia de hash, para perceber alteração de registros.
- Dados pessoais tratados conforme a LGPD (veja o README, seção Privacidade).

Como o .NET vai dentro do pacote, as correções de segurança dele só chegam numa versão nova
do GerentAll. A cada patch do .NET 10, o projeto publica uma versão de correção.
