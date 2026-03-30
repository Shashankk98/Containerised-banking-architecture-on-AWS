FROM amazoncorretto:21-alpine AS builder
WORKDIR /app
COPY target/banking-app-1.0.0.jar app.jar

FROM amazoncorretto:21-alpine
WORKDIR /app
RUN addgroup -S banking && adduser -S banking -G banking
USER banking
COPY --from=builder /app/app.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", \
  "-XX:+UseContainerSupport", \
  "-XX:MaxRAMPercentage=75.0", \
  "-Dserver.port=8080", \
  "-jar", "app.jar"]
