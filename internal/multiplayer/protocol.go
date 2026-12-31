package multiplayer

import (
	"encoding/binary"
	"encoding/json/jsontext"
	"encoding/json/v2"
	"errors"
	"io"
)

// Version changes when old clients cannot talk to the server any more.
const Version = 1

// On TCP, two bytes with the length come before each frame. A frame is either JSON or a packet, and packets also travel
// over UDP. The first byte tells them apart, because JSON starts with a brace. All numbers are little-endian.
//
//	state from a client   1, token [8], race uint16, body
//	state to a client     1, race uint16, slot uint8, body
//	ping from a client    2, token [8], any 8 bytes
//	pong to a client      2, the same 8 bytes, milliseconds of the server's clock as float64
//
// The server does not look into the body of a state.
const (
	packetState = 1
	packetPing  = 2

	maxFrame = 4096
	maxBody  = 128
	maxEvent = 1024
)

type token [8]byte

var errFrame = errors.New("frame has a bad length")

func readFrame(r io.Reader, buffer *[maxFrame]byte) ([]byte, error) {
	var head [2]byte
	if _, err := io.ReadFull(r, head[:]); err != nil {
		return nil, err
	}
	size := int(binary.LittleEndian.Uint16(head[:]))
	if size == 0 || size > maxFrame {
		return nil, errFrame
	}
	_, err := io.ReadFull(r, buffer[:size])
	return buffer[:size], err
}

// frame puts the length in front of a payload.
func frame(payload []byte) []byte {
	out := make([]byte, 2, 2+len(payload))
	binary.LittleEndian.PutUint16(out, uint16(len(payload)))
	return append(out, payload...)
}

// encode turns a message into a frame. The messages below always fit into JSON and into a frame.
func encode(message any) []byte {
	payload, err := json.Marshal(message)
	if err != nil {
		panic(err)
	}
	return frame(payload)
}

// A request is any JSON message of a client.
type request struct {
	Type    string         `json:"t"` // hello, profile, quick, create, join, leave, settings, start, vote, ready, finish, quit, event
	Version int            `json:"version"`
	Game    string         `json:"game"`
	Name    string         `json:"name"`
	Driver  int            `json:"driver"`
	Code    string         `json:"code"`
	Pick    string         `json:"pick"`
	Laps    int            `json:"laps"`
	Class   int            `json:"class"`
	Track   int            `json:"track"`
	Race    uint16         `json:"race"`
	Time    float64        `json:"time"`
	Kind    string         `json:"kind"`
	Values  jsontext.Value `json:"values"`
}

type (
	welcomeMessage struct {
		Type  string `json:"t"`
		Token string `json:"token"` // hex
		ID    int    `json:"id"`
		Game  *Game  `json:"game"`
	}
	errorMessage struct {
		Type string `json:"t"`
		Code string `json:"code"` // version, game, busy, code or full, the client has the texts
	}
	leftMessage struct {
		Type string `json:"t"`
	}
	// lobbyMessage is everything about a lobby. All players get it after each change.
	lobbyMessage struct {
		Type       string       `json:"t"`
		Code       string       `json:"code"` // empty for a public lobby
		Owner      int          `json:"owner"`
		Phase      phase        `json:"phase"`
		Ends       float64      `json:"ends"` // the server's clock when the phase ends, or 0
		Settings   Settings     `json:"settings"`
		Next       int          `json:"next"` // the track that comes next, if it is known
		Votes      []int        `json:"votes"`
		MinPlayers int          `json:"min_players"`
		Players    []playerInfo `json:"players"`
		Results    []raceResult `json:"results"`
	}
	playerInfo struct {
		ID     int    `json:"id"`
		Name   string `json:"name"`
		Driver int    `json:"driver"`
		Wins   int    `json:"wins"`
		Racing bool   `json:"racing"`
	}
	raceResult struct {
		Name string  `json:"name"`
		Time float64 `json:"time"` // 0 without a finish
	}
	raceMessage struct {
		Type  string     `json:"t"`
		Race  uint16     `json:"race"`
		Track int        `json:"track"`
		Laps  int        `json:"laps"`
		Class int        `json:"class"`
		Seed  uint32     `json:"seed"`
		Slots []slotInfo `json:"slots"` // in the order of the grid
	}
	slotInfo struct {
		ID     int    `json:"id"`
		Name   string `json:"name"`
		Driver int    `json:"driver"`
	}
	goMessage struct {
		Type string  `json:"t"`
		Race uint16  `json:"race"`
		At   float64 `json:"at"` // the server's clock
	}
	// slotMessage says that a player finished ("finished") or left the race ("gone").
	slotMessage struct {
		Type string  `json:"t"`
		Race uint16  `json:"race"`
		Slot int     `json:"slot"`
		Time float64 `json:"time"`
	}
	eventMessage struct {
		Type   string         `json:"t"`
		Race   uint16         `json:"race"`
		Slot   int            `json:"slot"`
		Kind   string         `json:"kind"`
		Values jsontext.Value `json:"values"`
	}
	endMessage struct {
		Type string `json:"t"`
		Race uint16 `json:"race"`
	}
)
