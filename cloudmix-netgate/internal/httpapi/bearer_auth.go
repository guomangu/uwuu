package httpapi

import (
	"crypto/subtle"
	"errors"
	"io"
	"net/http"
	"os"
	"strings"
)

const (
	DefaultBearerTokenFile = "/run/secrets/netgate_api_token"
	minBearerTokenBytes    = 32
	maxBearerTokenBytes    = 256
)

// BearerTokenAuthorizer validates an opaque admin token without logging it.
type BearerTokenAuthorizer struct {
	token []byte
}

func NewBearerTokenAuthorizer(token string) (*BearerTokenAuthorizer, error) {
	if len(token) < minBearerTokenBytes || len(token) > maxBearerTokenBytes {
		return nil, errors.New("admin token length is outside the accepted range")
	}
	for _, character := range []byte(token) {
		if character < 0x21 || character > 0x7e {
			return nil, errors.New("admin token must contain printable ASCII without whitespace")
		}
	}
	return &BearerTokenAuthorizer{token: []byte(token)}, nil
}

// NewBearerTokenAuthorizerFromFile reads a Podman secret file. A single final
// LF or CRLF is accepted; the token itself must be a printable ASCII value
// between 32 and 256 bytes. Callers must provision a cryptographically random
// token.
func NewBearerTokenAuthorizerFromFile(path string) (*BearerTokenAuthorizer, error) {
	if path == "" {
		path = DefaultBearerTokenFile
	}
	file, err := os.Open(path)
	if err != nil {
		return nil, errors.New("admin token secret is unavailable")
	}
	defer file.Close()

	raw, err := io.ReadAll(io.LimitReader(file, maxBearerTokenBytes+3))
	if err != nil || len(raw) > maxBearerTokenBytes+2 {
		return nil, errors.New("admin token secret cannot be read")
	}
	if strings.HasSuffix(string(raw), "\r\n") {
		raw = raw[:len(raw)-2]
	} else if strings.HasSuffix(string(raw), "\n") {
		raw = raw[:len(raw)-1]
	}
	return NewBearerTokenAuthorizer(string(raw))
}

func (a *BearerTokenAuthorizer) AuthorizeAdmin(r *http.Request) error {
	if a == nil || r == nil {
		return errAdminDenied
	}
	values := r.Header.Values("Authorization")
	if len(values) != 1 || !strings.HasPrefix(values[0], "Bearer ") {
		return errAdminDenied
	}
	provided := strings.TrimPrefix(values[0], "Bearer ")
	if len(provided) != len(a.token) ||
		subtle.ConstantTimeCompare([]byte(provided), a.token) != 1 {
		return errAdminDenied
	}
	return nil
}
