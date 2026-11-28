using System.Net;

namespace Mercadinho.Application.Autenticacao;

/// <summary>Os textos dos e-mails que o sistema manda.</summary>
public static class ModelosDeEmail
{
    private const string Laranja = "#F96436";
    private const string Ardosia = "#4E4E73";

    public static MensagemDeEmail CodigoParaTrocarSenha(string para, string nome, string codigo, int minutos)
    {
        const string assunto = "GerentAll: código para trocar a senha";

        var texto = $"""
            Olá, {nome}.

            Seu código para trocar a senha do GerentAll é: {codigo}

            Ele vale por {minutos} minutos e só pode ser usado uma vez.
            Se não foi você que pediu, ignore este e-mail. A senha atual continua valendo.
            """;

        // HTML simples, com estilos inline: muitos programas de e-mail
        // ignoram <style> e CSS externo.
        var html = $"""
            <!doctype html>
            <html lang="pt-BR">
            <body style="margin:0;padding:24px;background:#F1F1FA;font-family:Arial,Helvetica,sans-serif;color:#23233F;">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0">
                <tr><td align="center">
                  <table role="presentation" width="480" cellpadding="0" cellspacing="0"
                         style="max-width:480px;background:#FFFFFF;border-radius:14px;">
                    <tr><td style="padding:28px 32px 8px;">
                      <span style="font-size:20px;font-weight:800;color:{Laranja};">GerentAll</span>
                    </td></tr>
                    <tr><td style="padding:8px 32px;font-size:15px;line-height:22px;">
                      Olá, {WebUtility.HtmlEncode(nome)}.<br>
                      Use este código para trocar a sua senha:
                    </td></tr>
                    <tr><td align="center" style="padding:16px 32px;">
                      <span style="display:inline-block;padding:12px 24px;border-radius:10px;background:#FFF4E6;
                                   font-size:30px;font-weight:800;letter-spacing:8px;color:{Laranja};">{codigo}</span>
                    </td></tr>
                    <tr><td style="padding:8px 32px 28px;font-size:13px;line-height:20px;color:{Ardosia};">
                      Ele vale por {minutos} minutos e só pode ser usado uma vez.<br>
                      Se não foi você que pediu, ignore este e-mail. A senha atual continua valendo.
                    </td></tr>
                  </table>
                </td></tr>
              </table>
            </body>
            </html>
            """;

        return new MensagemDeEmail(para, assunto, texto, html);
    }
}
