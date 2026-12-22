# Se construye desde la raíz del repositorio, porque necesita también core/:
#   docker build -f server/Dockerfile -t truco-server .
FROM dart:3.13.7 AS build
WORKDIR /app

COPY core/pubspec.* core/
COPY server/pubspec.* server/
WORKDIR /app/server
RUN dart pub get --enforce-lockfile --no-example

COPY core/lib /app/core/lib
COPY server/bin bin
COPY server/lib lib
RUN dart compile exe bin/server.dart -o /app/truco-server

# Imagen final: el ejecutable y lo mínimo que usa Dart (incluye los
# certificados raíz, que hacen falta para conectarse a PostgreSQL con TLS).
FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /app/truco-server /truco-server
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/truco-server"]
