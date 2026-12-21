FROM golang:1.26-bookworm AS build
WORKDIR /src
COPY go.mod ./
COPY cmd ./cmd
COPY internal ./internal
RUN CGO_ENABLED=0 go build -trimpath -o /out/nimmy-gateway ./cmd/server/

FROM scratch
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=build /out/nimmy-gateway /nimmy-gateway
USER 65532:65532
EXPOSE 8080
ENTRYPOINT ["/nimmy-gateway"]
