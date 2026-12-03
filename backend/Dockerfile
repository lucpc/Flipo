# Imagem do backend para o deploy (Render, docs/04-arquitetura-tecnica.md).
# Construir a partir de backend/: docker build -t flipo-backend backend

FROM eclipse-temurin:21-jdk AS build
WORKDIR /src
COPY .mvn .mvn
COPY mvnw pom.xml ./
RUN ./mvnw -q -B dependency:go-offline
COPY src src
RUN ./mvnw -q -B -DskipTests package \
 && java -Djarmode=tools -jar target/backend-0.0.1-SNAPSHOT.jar extract --destination /app

# JRE completa: a extração de PDF abre um processo filho com o mesmo bin/java.
FROM eclipse-temurin:21-jre
RUN useradd --system --create-home flipo
WORKDIR /app
COPY --from=build /app .
USER flipo
EXPOSE 8080
# O heap fica fixo (JAVA_HEAP) porque, sem isso, a JVM o calcula pela RAM da máquina e
# não sobra memória para os processos filhos da extração de PDF.
ENV JAVA_HEAP=256m
ENTRYPOINT ["sh", "-c", "exec java -Xmx${JAVA_HEAP} -XX:+UseSerialGC -jar backend-0.0.1-SNAPSHOT.jar --server.port=${PORT:-8080}"]
