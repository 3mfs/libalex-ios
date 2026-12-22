FROM golang:1.24-alpine AS builder
WORKDIR /src
COPY go.mod main.go ./
RUN CGO_ENABLED=0 go build -o /bookmark-sidecar .

FROM alpine:3.21
COPY --from=builder /bookmark-sidecar /usr/local/bin/bookmark-sidecar
EXPOSE 8085
ENTRYPOINT ["/usr/local/bin/bookmark-sidecar"]
