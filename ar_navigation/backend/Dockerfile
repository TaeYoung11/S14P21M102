<<<<<<< Updated upstream
FROM rust:1.85-slim AS builder
=======
FROM rust:latest AS builder
>>>>>>> Stashed changes

WORKDIR /app
RUN apt-get update && apt-get install -y pkg-config libssl-dev && rm -rf /var/lib/apt/lists/*

COPY Cargo.toml Cargo.lock ./
RUN mkdir src && echo "fn main() {}" > src/main.rs && cargo build --release && rm -rf src

COPY src ./src
RUN touch src/main.rs && cargo build --release

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y ca-certificates libssl3 curl && rm -rf /var/lib/apt/lists/*
COPY --from=builder /app/target/release/ar_navigation /usr/local/bin/app

EXPOSE 8080
CMD ["app"]
