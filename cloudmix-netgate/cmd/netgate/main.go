package main

import (
	"context"
	"errors"
	"log"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"cloudmix-netgate/internal/egress"
	"cloudmix-netgate/internal/httpapi"
)

func main() {
	if os.Getenv("CLOUDMIX_NETGATE_ENABLED") != "true" {
		log.Printf("cloudmix-netgate is disabled; set CLOUDMIX_NETGATE_ENABLED=true to start the local mock API")
		return
	}
	authorizer, err := httpapi.NewBearerTokenAuthorizerFromFile(os.Getenv("NETGATE_API_TOKEN_FILE"))
	if err != nil {
		log.Printf("cloudmix-netgate cannot start: the admin token secret is unavailable or invalid")
		os.Exit(1)
	}

	listener, err := net.Listen("tcp", "127.0.0.1:8080")
	if err != nil {
		log.Fatalf("listen on loopback: %v", err)
	}
	server := &http.Server{
		Handler:           httpapi.NewHandlerWithAuthorizer(egress.NewMockDriver(), authorizer),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      30 * time.Second,
		IdleTimeout:       60 * time.Second,
		MaxHeaderBytes:    16 * 1024,
	}

	shutdown := make(chan os.Signal, 1)
	signal.Notify(shutdown, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		<-shutdown
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := server.Shutdown(ctx); err != nil {
			log.Printf("graceful shutdown: %v", err)
		}
	}()

	log.Printf("cloudmix-netgate mock API listening on %s", listener.Addr())
	if err := server.Serve(listener); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("serve: %v", err)
	}
}
