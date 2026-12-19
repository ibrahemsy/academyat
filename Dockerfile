FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

COPY backend/Academiyat.Api/Academiyat.Api.csproj backend/Academiyat.Api/
RUN dotnet restore backend/Academiyat.Api/Academiyat.Api.csproj

COPY backend/Academiyat.Api/ backend/Academiyat.Api/
RUN dotnet publish backend/Academiyat.Api/Academiyat.Api.csproj \
    --configuration Release \
    --output /app/publish \
    --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
COPY --from=build /app/publish .
COPY content/ /app/content/

ENV ASPNETCORE_URLS=http://+:8080
ENV Content__Root=/app/content
EXPOSE 8080

ENTRYPOINT ["dotnet", "Academiyat.Api.dll"]
