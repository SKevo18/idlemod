package ghosts

import (
	"sync"
	"time"
)

// A limiter counts what each address does in an interval.
type limiter struct {
	most     int
	interval time.Duration

	mu    sync.Mutex
	since time.Time
	done  map[string]int // by address
}

// allow counts something that an address does and reports whether it keeps the limit.
func (l *limiter) allow(address string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if now := time.Now(); now.Sub(l.since) >= l.interval {
		l.since, l.done = now, map[string]int{}
	}
	l.done[address]++
	return l.done[address] <= l.most
}
