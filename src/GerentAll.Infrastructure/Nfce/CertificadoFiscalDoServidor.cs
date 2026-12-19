using System.Security.Cryptography.X509Certificates;
using GerentAll.Application.Nfce;

namespace GerentAll.Infrastructure.Nfce;

/// <summary>
/// O certificado digital A1 (arquivo .pfx) da loja. O caminho e a senha vêm só do arquivo de configuração
/// do servidor (<c>Nfce:Certificado:Caminho</c> e <c>Nfce:Certificado:Senha</c>, em <c>api.json</c> ou no
/// <c>api.env</c>): nunca vão para o banco, para a API nem para o log. Aqui só se confere se abre e quando vence.
/// </summary>
public class CertificadoFiscalDoServidor(string? caminho, string? senha, TimeProvider relogio) : ICertificadoFiscal
{
    /// <summary>Avisa a tela quando faltam menos que isto para vencer.</summary>
    public static readonly TimeSpan AvisoDeVencimento = TimeSpan.FromDays(30);

    public CertificadoDto Situacao()
    {
        if (string.IsNullOrWhiteSpace(caminho))
            return new CertificadoDto(false, null, null);
        // Os problemas não dizem o caminho nem a senha: a tela é de gestão, mas o texto pode ser copiado por aí.
        if (string.IsNullOrEmpty(senha))
            return new CertificadoDto(true, null, "Falta a senha do certificado digital no arquivo de configuração do servidor.");
        if (!File.Exists(caminho))
            return new CertificadoDto(true, null, "O arquivo do certificado digital não foi encontrado no servidor.");
        try
        {
            using var certificado = X509CertificateLoader.LoadPkcs12FromFile(caminho, senha, X509KeyStorageFlags.EphemeralKeySet);
            var validoAte = certificado.NotAfter.ToUniversalTime();
            if (!certificado.HasPrivateKey)
                return new CertificadoDto(true, validoAte, "O certificado digital não tem a chave privada (precisa ser o A1, arquivo .pfx).");
            if (validoAte <= relogio.GetUtcNow().UtcDateTime)
                return new CertificadoDto(true, validoAte, $"O certificado digital venceu em {certificado.NotAfter:dd/MM/yyyy}.");
            return new CertificadoDto(true, validoAte, null);
        }
        catch (System.Security.Cryptography.CryptographicException)
        {
            return new CertificadoDto(true, null, "O certificado digital não abriu: confira o arquivo e a senha.");
        }
    }
}
