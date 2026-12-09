package httpapi

import (
	"sync"
	"time"
)

const maxTrackedRateLimitClients = 256

type rateLimitEntry struct {
	windowStart time.Time
	requests    uint
}

// mutationRateLimiter is a bounded fixed-window limiter for state-changing
// admin requests. Client identities come from the socket RemoteAddr only.
type mutationRateLimiter struct {
	mu      sync.Mutex
	limit   uint
	window  time.Duration
	clients map[string]rateLimitEntry
}

func newMutationRateLimiter(limit uint, window time.Duration) *mutationRateLimiter {
	return &mutationRateLimiter{
		limit:   limit,
		window:  window,
		clients: make(map[string]rateLimitEntry),
	}
}

func (l *mutationRateLimiter) allow(client string, now time.Time) bool {
	if l == nil || l.limit == 0 || l.window <= 0 {
		return false
	}
	l.mu.Lock()
	defer l.mu.Unlock()

	for identity, entry := range l.clients {
		if !now.Before(entry.windowStart.Add(l.window)) {
			delete(l.clients, identity)
		}
	}
	entry, exists := l.clients[client]
	if !exists {
		if len(l.clients) >= maxTrackedRateLimitClients {
			return false
		}
		l.clients[client] = rateLimitEntry{windowStart: now, requests: 1}
		return true
	}
	if entry.requests >= l.limit {
		return false
	}
	entry.requests++
	l.clients[client] = entry
	return true
}
