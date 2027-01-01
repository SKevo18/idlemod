package multiplayer

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/hex"
	"encoding/json/v2"
	"net"
	"strings"
	"testing"
	"time"
)

type testClient struct {
	t     *testing.T
	conn  net.Conn
	udp   net.Conn
	token []byte
}

func startServer(t *testing.T) string {
	t.Helper()
	rules := DefaultRules
	rules.Vote, rules.Results, rules.GoDelay = 200*time.Millisecond, 100*time.Millisecond, 50*time.Millisecond
	server, err := Listen("127.0.0.1:0", map[string]*Game{"test": testGame}, rules)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(t.Context())
	ended := make(chan error, 1)
	go func() { ended <- server.Run(ctx) }()
	t.Cleanup(func() {
		cancel()
		if err := <-ended; err != nil {
			t.Errorf("Run() = %v", err)
		}
	})
	return server.Addr().String()
}

func connect(t *testing.T, address, name string) *testClient {
	t.Helper()
	c := &testClient{t: t}
	var err error
	if c.conn, err = net.Dial("tcp", address); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.conn.Close() })
	if c.udp, err = net.Dial("udp", address); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.udp.Close() })
	c.say(map[string]any{"t": "hello", "version": Version, "game": "test", "name": name, "driver": 2})
	c.token, err = hex.DecodeString(c.hear("welcome")["token"].(string))
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func (c *testClient) say(message map[string]any) {
	c.t.Helper()
	if _, err := c.conn.Write(encode(message)); err != nil {
		c.t.Fatal(err)
	}
}

func (c *testClient) next() []byte {
	c.t.Helper()
	var buffer [maxFrame]byte
	c.conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	payload, err := readFrame(c.conn, &buffer)
	if err != nil {
		c.t.Fatal(err)
	}
	return payload
}

// hear waits for a message of a type.
func (c *testClient) hear(kind string) map[string]any {
	c.t.Helper()
	for {
		payload := c.next()
		if payload[0] != '{' {
			continue
		}
		var message map[string]any
		if err := json.Unmarshal(payload, &message); err != nil {
			c.t.Fatal(err)
		}
		if message["t"] == kind {
			return message
		}
	}
}

func (c *testClient) state(race uint16, body string) []byte {
	packet := append([]byte{packetState}, c.token...)
	return append(binary.LittleEndian.AppendUint16(packet, race), body...)
}

func (c *testClient) ping() {
	c.t.Helper()
	question := append(append([]byte{packetPing}, c.token...), "12345678"...)
	if _, err := c.udp.Write(question); err != nil {
		c.t.Fatal(err)
	}
	if answer := c.packet(); len(answer) != len(question) || string(answer[1:9]) != "12345678" {
		c.t.Fatalf("pong = %q", answer)
	}
}

func (c *testClient) packet() []byte {
	c.t.Helper()
	buffer := make([]byte, 2048)
	c.udp.SetReadDeadline(time.Now().Add(5 * time.Second))
	n, err := c.udp.Read(buffer)
	if err != nil {
		c.t.Fatal(err)
	}
	return buffer[:n]
}

func TestRace(t *testing.T) {
	address := startServer(t)
	a, b := connect(t, address, " Anna\n "), connect(t, address, "anna")
	a.say(map[string]any{"t": "quick"})
	a.hear("lobby")
	b.say(map[string]any{"t": "quick"})
	a.ping()
	start := a.hear("race")
	b.hear("race")
	number := uint16(start["race"].(float64))
	slots := start["slots"].([]any)
	names := []string{slots[0].(map[string]any)["name"].(string), slots[1].(map[string]any)["name"].(string)}
	if !(names[0] == "Anna" && names[1] == "anna (2)" || names[1] == "Anna" && names[0] == "anna (2)") {
		t.Fatalf("names = %q", names)
	}
	slotOfB := 1
	if names[1] != "Anna" {
		slotOfB = 2
	}
	for _, c := range []*testClient{a, b} {
		c.say(map[string]any{"t": "ready", "race": number})
	}
	a.hear("go")
	b.hear("go")

	// a has UDP, b only TCP
	b.say(map[string]any{"t": "event", "race": number, "kind": "item", "values": map[string]any{"id": 3}})
	event := a.hear("event")
	if event["slot"] != float64(slotOfB) || event["values"].(map[string]any)["id"] != 3.0 {
		t.Errorf("event = %v", event)
	}
	if _, err := b.conn.Write(frame(b.state(number, "over tcp"))); err != nil {
		t.Fatal(err)
	}
	want := append([]byte{packetState, byte(number), byte(number >> 8), byte(slotOfB)}, "over tcp"...)
	if got := a.packet(); !bytes.Equal(got, want) {
		t.Errorf("packet = %q, want %q", got, want)
	}
	if _, err := a.udp.Write(a.state(number, "over udp")); err != nil {
		t.Fatal(err)
	}
	got := b.next()
	for got[0] == '{' {
		got = b.next()
	}
	if !bytes.HasSuffix(got, []byte("over udp")) {
		t.Errorf("frame = %q, want the state of a", got)
	}

	// A game that stands still gets no states over TCP until it is back.
	time.Sleep(silentTimeout)
	if _, err := a.udp.Write(a.state(number, "missed")); err != nil {
		t.Fatal(err)
	}
	a.ping()
	if _, err := b.conn.Write(frame(b.state(number, "back"))); err != nil {
		t.Fatal(err)
	}
	a.packet()
	if _, err := a.udp.Write(a.state(number, "again")); err != nil {
		t.Fatal(err)
	}
	for got = b.next(); got[0] == '{'; {
		got = b.next()
	}
	if !bytes.HasSuffix(got, []byte("again")) {
		t.Errorf("frame = %q, want only the state after the break", got)
	}

	a.say(map[string]any{"t": "finish", "race": number, "time": 61.5})
	b.say(map[string]any{"t": "quit", "race": number})
	b.hear("end")
	for {
		lobby := b.hear("lobby")
		if results := lobby["results"].([]any); len(results) == 2 {
			if first := results[0].(map[string]any); first["name"] != "Anna" || first["time"] != 61.5 {
				t.Errorf("results = %v", results)
			}
			break
		}
	}
}

func TestPrivateRoom(t *testing.T) {
	address := startServer(t)
	a, b, c := connect(t, address, "a"), connect(t, address, "b"), connect(t, address, "")
	a.say(map[string]any{"t": "create"})
	code := a.hear("lobby")["code"].(string)
	if len(code) != codeLength {
		t.Fatalf("code = %q", code)
	}
	b.say(map[string]any{"t": "join", "code": " " + strings.ToLower(code)})
	if players := b.hear("lobby")["players"].([]any); len(players) != 2 {
		t.Errorf("players = %v, want 2", players)
	}
	c.say(map[string]any{"t": "join", "code": "?????"})
	c.hear("error")
	c.say(map[string]any{"t": "quick"})
	lobby := c.hear("lobby")
	if players := lobby["players"].([]any); lobby["code"] != "" || len(players) != 1 {
		t.Errorf("quick play led to %v, want an empty public lobby", lobby)
	}
	if name := lobby["players"].([]any)[0].(map[string]any)["name"].(string); !strings.HasPrefix(name, "Chicken ") {
		t.Errorf("name = %q, want a number", name)
	}
}

func TestPublicLobbyOverflows(t *testing.T) {
	address := startServer(t)
	for i := range testGame.MaxPlayers + 1 {
		c := connect(t, address, "p")
		c.say(map[string]any{"t": "quick"})
		want := i%testGame.MaxPlayers + 1
		if players := c.hear("lobby")["players"].([]any); len(players) != want {
			t.Errorf("player %d is in a lobby of %d, want %d", i+1, len(players), want)
		}
	}
}

// The clock of the lobbies stands still while there are none.
func TestRacesStartAfterServerWasEmpty(t *testing.T) {
	address := startServer(t)
	for _, name := range []string{"first", "second"} {
		a, b := connect(t, address, name), connect(t, address, name)
		a.say(map[string]any{"t": "quick"})
		b.say(map[string]any{"t": "quick"})
		a.hear("race")
		b.hear("race")
		for _, c := range []*testClient{a, b} {
			c.say(map[string]any{"t": "leave"})
			c.hear("left")
		}
	}
}

func FuzzHandle(f *testing.F) {
	f.Add([]byte(`{"t":"event","race":1,"kind":"x","values":{"a":1}}`))
	f.Add([]byte(`{"t":"vote","track":-1}`))
	f.Add([]byte{packetState, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0})
	f.Fuzz(func(t *testing.T, payload []byte) {
		if len(payload) == 0 || len(payload) > maxFrame {
			return
		}
		s := &Server{games: map[string]*Game{"test": testGame}, rules: DefaultRules, start: time.Now(),
			steps: time.NewTicker(time.Hour), clients: map[token]*client{}}
		here, there := net.Pipe()
		defer here.Close()
		defer there.Close()
		c := &client{game: testGame, conn: here, queue: make(chan []byte, queueFrames)}
		c.client = c
		c.send = func([]byte) {}
		s.clients[c.token] = c
		s.enterLobby(c, s.newLobby(c, "CODE2"))
		c.lobby.start(&c.player, s.start)
		c.lobby.step(s.start.Add(DefaultRules.Vote))
		s.handle(c, payload)
	})
}
