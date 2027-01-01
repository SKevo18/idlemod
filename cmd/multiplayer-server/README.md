# Multiplayer server

The server for the online races of the mod Multiplayer. The public one is `play-og.moorhuhn.online:24570`.

```bash
go build ./cmd/multiplayer-server
./multiplayer-server -listen :24570
```

It needs one port that is open for TCP and UDP. One server has the lobbies of all games, and `-games mhk_2` limits it to some of them. `-help` shows the other options.

Players type `server example.com:24570` in the console of the game, which opens with the key left of the 1.

The server only passes on where the karts are, so it believes what each player sends. The connection is not encrypted.
