// Command ghost-server runs the leaderboards for time trials in the Moorhuhn Kart games.
package main

import (
	"context"
	"errors"
	"flag"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/SKevo18/restomod/internal/ghosts"
)

func main() {
	if err := run(); err != nil {
		slog.Error("the server ended", "error", err)
		os.Exit(1)
	}
}

func run() (err error) {
	address := flag.String("listen", ":24580", "address for HTTP")
	folder := flag.String("data", "ghosts", "folder for the runs")
	ipHeader := flag.String("ip-header", "", "header with the address of the player, only behind a reverse proxy that sets it")
	maxBytes := flag.Int64("max-bytes", 5<<30, "size of all recordings at which the server takes no more")
	flag.Parse()

	games, err := ghosts.Games()
	if err != nil {
		return err
	}
	store, err := ghosts.Open(*folder, *maxBytes)
	if err != nil {
		return err
	}
	defer func() { err = errors.Join(err, store.Close()) }()

	listener, err := net.Listen("tcp", *address)
	if err != nil {
		return err
	}
	server := &http.Server{
		Handler:           ghosts.NewServer(games, store, *ipHeader).Handler(),
		ReadHeaderTimeout: 10 * time.Second,
		ReadTimeout:       time.Minute,
		WriteTimeout:      time.Minute,
		IdleTimeout:       2 * time.Minute,
		MaxHeaderBytes:    16 << 10,
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	ended := make(chan error, 1)
	go func() { ended <- server.Serve(listener) }()
	slog.Info("listening", "address", listener.Addr().String())
	select {
	case err := <-ended:
		return err
	case <-ctx.Done():
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	return server.Shutdown(ctx)
}
