// Command multiplayer-server runs the lobbies for online races in the Moorhuhn Kart games.
package main

import (
	"context"
	"flag"
	"fmt"
	"log/slog"
	"maps"
	"os"
	"os/signal"
	"slices"
	"strings"
	"syscall"

	"github.com/moorhuhn-os/restomod/internal/multiplayer"
)

func main() {
	if err := run(); err != nil {
		slog.Error("the server ended", "error", err)
		os.Exit(1)
	}
}

func run() error {
	games, err := multiplayer.Games()
	if err != nil {
		return err
	}
	all := strings.Join(slices.Sorted(maps.Keys(games)), ",")

	rules := multiplayer.DefaultRules
	address := flag.String("listen", ":24570", "address for TCP and UDP")
	only := flag.String("games", all, "IDs of the games to serve")
	flag.DurationVar(&rules.Vote, "vote", rules.Vote, "time for the vote")
	flag.DurationVar(&rules.AfterFirst, "after-first", rules.AfterFirst, "shortest time from the first finish to the end of a race")
	flag.IntVar(&rules.MinPlayers, "min-players", rules.MinPlayers, "players that a public lobby waits for")
	flag.StringVar(&rules.PublicPick, "public-pick", rules.PublicPick, "how public lobbies choose tracks: vote or random")
	flag.Parse()
	if rules.PublicPick != "vote" && rules.PublicPick != "random" {
		return fmt.Errorf("-public-pick is vote or random, not %q", rules.PublicPick)
	}

	served := map[string]*multiplayer.Game{}
	for id := range strings.SplitSeq(*only, ",") {
		if games[id] == nil {
			return fmt.Errorf("there is no game %q, only %s", id, all)
		}
		served[id] = games[id]
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	server, err := multiplayer.Listen(*address, served, rules)
	if err != nil {
		return err
	}
	slog.Info("listening", "address", server.Addr().String(), "games", *only)
	return server.Run(ctx)
}
