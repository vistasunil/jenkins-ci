FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /src
COPY pom.xml .
RUN mvn -B -q dependency:go-offline
COPY src ./src
RUN mvn -B -q clean package -DskipTests

FROM eclipse-temurin:21-jre
LABEL org.opencontainers.image.title="orders-api"
ENV APP_HOME=/opt/app
RUN useradd -u 10001 -m appuser && mkdir -p ${APP_HOME} && chown appuser ${APP_HOME}
WORKDIR ${APP_HOME}
COPY --from=build --chown=appuser /src/target/*.jar app.jar
USER appuser
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s --retries=3 \
  CMD ["sh","-c","curl -fsS http://localhost:8080/health || exit 1"]
ENTRYPOINT ["java","-jar","/opt/app/app.jar"]
