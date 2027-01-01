// Package multiplayer is the server for online races. It runs the lobbies of all games and passes the states and events
// of the karts on to the other players. The games themselves run at the players.
package multiplayer

import (
	"cmp"
	"context"
	"crypto/rand"
	"encoding/binary"
	"encoding/hex"
	"encoding/json/v2"
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net"
	"net/netip"
	"slices"
	"strings"
	"sync"
	"time"
	"unicode"
)

const (
	stepTime       = 50 * time.Millisecond
	helloTimeout   = 10 * time.Second
	idleTimeout    = 90 * time.Second // a game does not answer while it loads a track
	writeTimeout   = 10 * time.Second
	udpTimeout     = 5 * time.Second // then states go over TCP
	silentTimeout  = 3 * time.Second // then a game stands still and gets no states over TCP, which would only pile up
	queueFrames    = 512
	maxPerSecond   = 200 // frames and packets of one client
	maxPlayers     = 5000
	maxPerAddress  = 32
	maxNameLetters = 16

	codeLetters = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789" // without letters that look alike
	codeLength  = 5
)

// A Server has the lobbies of all games. One lock protects everything, because each step is short.
type Server struct {
	games map[string]*Game
	rules Rules
	start time.Time
	tcp   *net.TCPListener
	udp   *net.UDPConn
	steps *time.Ticker // only runs while there are lobbies

	mu        sync.Mutex
	lobbies   []*lobby
	clients   map[token]*client
	addresses map[netip.Addr]int
	lastID    int
}

type client struct {
	player
	token   token
	game    *Game
	conn    net.Conn
	queue   chan []byte
	udpAddr netip.AddrPort
	udpSeen time.Time
	heard   time.Time // over TCP or UDP

	second time.Time // for the limit of messages
	count  int

	dropOnce sync.Once
	reason   string // why the connection ended
}

// drop closes the connection. Only the first reason counts, because the others follow from it.
func (c *client) drop(reason string) {
	c.dropOnce.Do(func() {
		c.reason = reason
		c.conn.Close()
	})
}

// The texts are the codes that clients get.
var (
	errVersion = errors.New("version")
	errGame    = errors.New("game")
	errBusy    = errors.New("busy")
)

// Listen opens the same port for TCP and UDP.
func Listen(address string, games map[string]*Game, rules Rules) (*Server, error) {
	tcp, err := net.Listen("tcp", address)
	if err != nil {
		return nil, err
	}
	at := tcp.Addr().(*net.TCPAddr)
	udp, err := net.ListenUDP("udp", &net.UDPAddr{IP: at.IP, Port: at.Port, Zone: at.Zone})
	if err != nil {
		return nil, errors.Join(err, tcp.Close())
	}
	steps := time.NewTicker(stepTime)
	steps.Stop()
	return &Server{games: games, rules: rules, start: time.Now(), tcp: tcp.(*net.TCPListener), udp: udp, steps: steps,
		clients: map[token]*client{}, addresses: map[netip.Addr]int{}}, nil
}

// Addr is the address of both ports.
func (s *Server) Addr() net.Addr { return s.tcp.Addr() }

// Run serves until the context ends.
func (s *Server) Run(ctx context.Context) error {
	var group sync.WaitGroup
	defer group.Wait()
	ctx, cancel := context.WithCancelCause(ctx)
	defer cancel(nil)

	group.Go(func() { cancel(s.accept(ctx, &group)) })
	group.Go(func() { cancel(s.readPackets()) })
	defer s.steps.Stop()
	for {
		select {
		case now := <-s.steps.C:
			s.step(now)
		case <-ctx.Done():
			// Everything else is waiting for the network and ends with its connection.
			err := errors.Join(s.tcp.Close(), s.udp.Close())
			if cause := context.Cause(ctx); !errors.Is(cause, context.Canceled) {
				return cause
			}
			return err
		}
	}
}

func (s *Server) clock(t time.Time) float64 { return t.Sub(s.start).Seconds() * 1000 }

func (s *Server) step(now time.Time) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, l := range s.lobbies {
		l.step(now)
	}
}

func (s *Server) accept(ctx context.Context, group *sync.WaitGroup) error {
	for {
		conn, err := s.tcp.Accept()
		if ctx.Err() != nil {
			return nil
		}
		if err != nil {
			// For example too many open files. The next one can work again.
			slog.Warn("cannot accept a connection", "error", err)
			select {
			case <-time.After(100 * time.Millisecond):
				continue
			case <-ctx.Done():
				return nil
			}
		}
		group.Go(func() { s.serve(ctx, conn) })
	}
}

func (s *Server) serve(ctx context.Context, conn net.Conn) {
	defer conn.Close()
	defer context.AfterFunc(ctx, func() { conn.Close() })()

	var buffer [maxFrame]byte
	conn.SetReadDeadline(time.Now().Add(helloTimeout))
	payload, err := readFrame(conn, &buffer)
	if err != nil {
		return
	}
	var hello request
	if err := json.Unmarshal(payload, &hello); err != nil || hello.Type != "hello" {
		return
	}
	c, err := s.join(conn, hello)
	if err != nil {
		conn.SetWriteDeadline(time.Now().Add(writeTimeout))
		conn.Write(encode(errorMessage{"error", err.Error()}))
		return
	}
	slog.Info("player joined", "game", c.game.ID, "id", c.id)

	done := make(chan struct{})
	go func() {
		defer close(done)
		c.write()
	}()
	for {
		conn.SetReadDeadline(time.Now().Add(idleTimeout))
		payload, err := readFrame(conn, &buffer)
		if err != nil {
			c.drop(err.Error())
			break
		}
		if !s.handle(c, payload) {
			break
		}
	}
	s.leave(c)
	<-done
	slog.Info("player left", "game", c.game.ID, "id", c.id, "reason", c.reason)
}

// write sends the queue until it is closed or the connection fails.
func (c *client) write() {
	for frame := range c.queue {
		c.conn.SetWriteDeadline(time.Now().Add(writeTimeout))
		if _, err := c.conn.Write(frame); err != nil {
			c.drop(err.Error()) // also ends the reading
			return
		}
	}
}

func addressOf(conn net.Conn) netip.Addr {
	at, _ := netip.ParseAddrPort(conn.RemoteAddr().String())
	return at.Addr().Unmap()
}

func (s *Server) join(conn net.Conn, hello request) (*client, error) {
	if hello.Version != Version {
		return nil, errVersion
	}
	game := s.games[hello.Game]
	if game == nil {
		return nil, errGame
	}
	c := &client{game: game, conn: conn, queue: make(chan []byte, queueFrames)}
	c.client = c
	rand.Read(c.token[:])
	c.send = func(frame []byte) {
		select {
		case c.queue <- frame:
		default:
			c.drop("too slow to follow")
		}
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	address := addressOf(conn)
	if len(s.clients) >= maxPlayers || s.addresses[address] >= maxPerAddress {
		return nil, errBusy
	}
	s.addresses[address]++
	s.clients[c.token] = c
	s.lastID++
	c.id = s.lastID
	c.setProfile(hello)
	c.send(encode(welcomeMessage{"welcome", hex.EncodeToString(c.token[:]), c.id, game}))
	return c, nil
}

func (s *Server) leave(c *client) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.leaveLobby(c)
	delete(s.clients, c.token)
	address := addressOf(c.conn)
	if s.addresses[address]--; s.addresses[address] == 0 {
		delete(s.addresses, address)
	}
	close(c.queue)
}

func (s *Server) leaveLobby(c *client) {
	l := c.lobby
	if l == nil {
		return
	}
	l.remove(&c.player)
	if len(l.players) == 0 {
		s.lobbies = slices.DeleteFunc(s.lobbies, func(other *lobby) bool { return other == l })
	}
	if len(s.lobbies) == 0 {
		s.steps.Stop()
	}
}

func (s *Server) enterLobby(c *client, l *lobby) {
	s.leaveLobby(c)
	c.name = freeName(c.name, l.players)
	l.add(&c.player)
}

func (s *Server) newLobby(c *client, code string) *lobby {
	if len(s.lobbies) == 0 {
		s.steps.Reset(stepTime)
	}
	l := newLobby(c.game, &s.rules, s.clock, code)
	s.lobbies = append(s.lobbies, l)
	return l
}

func (c *client) setProfile(r request) {
	c.name = cmp.Or(CleanName(r.Name), fmt.Sprintf("Chicken %d", c.id))
	c.driver = min(max(r.Driver, 1), len(c.game.Drivers))
}

// CleanName keeps the letters of a name that every game can show. The result can be empty.
func CleanName(name string) string {
	name = strings.Map(func(r rune) rune {
		if r == unicode.ReplacementChar || !unicode.IsPrint(r) {
			return -1
		}
		return r
	}, name)
	letters := []rune(strings.Join(strings.Fields(name), " "))
	return strings.TrimSpace(string(letters[:min(len(letters), maxNameLetters)]))
}

// freeName adds a number to a name that somebody in the lobby has.
func freeName(name string, others []*player) string {
	free := name
	for i := 2; slices.ContainsFunc(others, func(p *player) bool { return strings.EqualFold(p.name, free) }); i++ {
		free = fmt.Sprintf("%s (%d)", name, i)
	}
	return free
}

func newCode() string {
	random := make([]byte, codeLength)
	rand.Read(random)
	for i, b := range random {
		random[i] = codeLetters[int(b)%len(codeLetters)] // 32 letters, so all have the same chance
	}
	return string(random)
}

// allow counts a message and reports whether the client keeps the limit.
func (c *client) allow(now time.Time) bool {
	c.heard = now
	if now.Sub(c.second) >= time.Second {
		c.second, c.count = now, 0
	}
	c.count++
	return c.count <= maxPerSecond
}

// handle works on a frame. It drops a client that does not follow the protocol and returns false.
func (s *Server) handle(c *client, payload []byte) bool {
	if payload[0] != '{' {
		s.handlePacket(payload, netip.AddrPort{})
		return true
	}
	var r request
	if err := json.Unmarshal(payload, &r); err != nil {
		c.drop("invalid message: " + err.Error())
		return false
	}
	now := time.Now()
	s.mu.Lock()
	defer s.mu.Unlock()
	if !c.allow(now) {
		c.drop("too many messages")
		return false
	}

	switch r.Type {
	case "profile":
		c.setProfile(r)
		if l := c.lobby; l != nil {
			others := slices.DeleteFunc(slices.Clone(l.players), func(p *player) bool { return p == &c.player })
			c.name = freeName(c.name, others)
			l.changed = true
		}
		return true
	case "quick":
		i := slices.IndexFunc(s.lobbies, func(l *lobby) bool { return l.game == c.game && l.code == "" && !l.isFull() })
		if c.lobby != nil && c.lobby.code == "" {
			return true
		}
		if i >= 0 {
			s.enterLobby(c, s.lobbies[i])
		} else {
			s.enterLobby(c, s.newLobby(c, ""))
		}
		return true
	case "create":
		code := newCode()
		for s.find(c.game, code) != nil {
			code = newCode()
		}
		s.enterLobby(c, s.newLobby(c, code))
		return true
	case "join":
		l := s.find(c.game, strings.ToUpper(strings.TrimSpace(r.Code)))
		switch {
		case l == nil:
			c.send(encode(errorMessage{"error", "code"}))
		case l == c.lobby:
		case l.isFull():
			c.send(encode(errorMessage{"error", "full"}))
		default:
			s.enterLobby(c, l)
		}
		return true
	}

	if c.lobby != nil { // otherwise the player left while the message was on its way
		s.handleInLobby(c, r, now)
	}
	return true
}

func (s *Server) handleInLobby(c *client, r request, now time.Time) {
	l := c.lobby
	switch r.Type {
	case "leave":
		s.leaveLobby(c)
		c.send(encode(leftMessage{"left"}))
	case "settings":
		l.configure(&c.player, Settings{r.Pick, r.Laps, r.Class})
	case "start":
		l.start(&c.player, now)
	case "vote":
		l.castVote(&c.player, r.Track)
	case "ready":
		l.ready(&c.player, r.Race)
	case "finish":
		l.finish(&c.player, r.Race, r.Time, now)
	case "quit":
		if l.slotOf(&c.player, r.Race) >= 0 {
			l.quit(&c.player)
		}
	case "event":
		i := l.slotOf(&c.player, r.Race)
		if i < 0 || len(r.Values) > maxEvent || len(r.Kind) > 32 || r.Values.Kind() != '{' {
			break
		}
		frame := encode(eventMessage{"event", r.Race, i + 1, r.Kind, r.Values})
		for _, other := range l.race.slots {
			if other.player != nil && other.player != &c.player {
				other.player.send(frame)
			}
		}
	}
}

// find returns the private room with a code.
func (s *Server) find(game *Game, code string) *lobby {
	i := slices.IndexFunc(s.lobbies, func(l *lobby) bool { return l.game == game && l.code != "" && l.code == code })
	if i < 0 {
		return nil
	}
	return s.lobbies[i]
}

func (s *Server) readPackets() error {
	var buffer [maxFrame]byte
	for {
		n, from, err := s.udp.ReadFromUDPAddrPort(buffer[:])
		if errors.Is(err, net.ErrClosed) {
			return nil
		}
		// Windows reports here that an earlier packet did not reach its target.
		if err == nil && n > 0 {
			s.handlePacket(buffer[:n], from)
		}
	}
}

// handlePacket works on a packet that came over UDP, or over TCP if there is no address. Only a client with a valid token
// gets an answer, and it is never longer than the question.
func (s *Server) handlePacket(packet []byte, from netip.AddrPort) {
	const head = 1 + len(token{})
	if len(packet) < head {
		return
	}
	now := time.Now()
	s.mu.Lock()
	c := s.clients[token(packet[1:head])]
	if c == nil || !c.allow(now) {
		s.mu.Unlock()
		return
	}
	if from.IsValid() {
		c.udpAddr, c.udpSeen = from, now
	}

	var out []byte
	var targets []netip.AddrPort
	switch body := packet[head:]; {
	case packet[0] == packetPing && len(body) == 8:
		out = binary.LittleEndian.AppendUint64(append([]byte{packetPing}, body...), math.Float64bits(s.clock(now)))
		if from.IsValid() {
			targets = append(targets, from)
		} else {
			c.send(frame(out))
		}
	case packet[0] == packetState && len(body) >= 2 && len(body) <= 2+maxBody && c.lobby != nil:
		number := binary.LittleEndian.Uint16(body)
		i := c.lobby.slotOf(&c.player, number)
		if i < 0 {
			break
		}
		out = append(binary.LittleEndian.AppendUint16([]byte{packetState}, number), byte(i+1))
		out = append(out, body[2:]...)
		var framed []byte
		for _, other := range c.lobby.race.slots {
			if other.player == nil || other.player == &c.player {
				continue
			}
			to := other.player.client
			if now.Sub(to.udpSeen) < udpTimeout {
				targets = append(targets, to.udpAddr)
				continue
			}
			if now.Sub(to.heard) >= silentTimeout {
				continue
			}
			if framed == nil {
				framed = frame(out)
			}
			// The next state replaces this one, so a slow connection can miss it.
			if len(to.queue) < queueFrames/4 {
				to.send(framed)
			}
		}
	}
	s.mu.Unlock()
	for _, to := range targets {
		s.udp.WriteToUDPAddrPort(out, to) // a lost packet is normal
	}
}
