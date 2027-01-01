# Ghost server

The server for the leaderboards and ghosts of the mod Time Trials, with a website. The public one is [time-trials-og.moorhuhn.online](https://time-trials-og.moorhuhn.online).

```bash
go build ./cmd/ghost-server
./ghost-server -listen :24580 -data ghosts
```

The folder `ghosts` then has all the runs. Behind a reverse proxy, name the header that has the address of the player, for example `-ip-header X-Real-IP`.

Players type `ghost_server https://example.com` in the console of the game, which opens with the key left of the 1.

## What the server knows

The server believes the times. With each run, the mod also sends which mods were on, their versions and their changed settings. The website shows them next to the run, and the games do not. It marks mods that are not from this repository, changed files, and another version of the game. All of this comes from the computer of the player, so it is a hint and no proof.

There are no accounts for players. A code follows each name, and the server makes it from the internet address of the player with a secret key. The same name with another code is probably another player. It can also be the same one after the address has changed.

## Moderators

Moderators log in with the link at the end of each page. They can flag a run with a reason, which everybody can see. They can also hide it. A hidden run is not on the leaderboard and not in the games, and the website only shows it with the filter "Hidden runs".

The account `root` adds and removes moderators. Each one gets a random password and can change it. This command creates `root` or gives it a new password, also while the server runs:

```bash
./ghost-server -data ghosts -reset-root
```

To delete a run for good, stop the server and remove its line in `runs.jsonl`.
