# Build da API (o app Flutter, em frontend/, não roda em container)
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

# Restaura primeiro só com os .csproj para aproveitar o cache das camadas
COPY src/GerentAll.Domain/GerentAll.Domain.csproj src/GerentAll.Domain/
COPY src/GerentAll.Application/GerentAll.Application.csproj src/GerentAll.Application/
COPY src/GerentAll.Infrastructure/GerentAll.Infrastructure.csproj src/GerentAll.Infrastructure/
COPY src/GerentAll.Api/GerentAll.Api.csproj src/GerentAll.Api/
RUN dotnet restore src/GerentAll.Api/GerentAll.Api.csproj

COPY src/ src/
RUN dotnet publish src/GerentAll.Api/GerentAll.Api.csproj -c Release -o /app --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=build /app .
ENV ASPNETCORE_URLS=http://+:8080
EXPOSE 8080
# Usuário sem privilégios já incluso na imagem oficial
USER app
ENTRYPOINT ["dotnet", "GerentAll.Api.dll"]
