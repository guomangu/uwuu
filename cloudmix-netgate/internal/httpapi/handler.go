package httpapi

import (
	"bytes"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"cloudmix-netgate/internal/egress"
)

const basePath = "/api/netgate/v1"
const maxRequestBytes = 16 * 1024

var (
	countryPattern = regexp.MustCompile(`^[A-Z]{2}$`)
	nodeIDPattern  = regexp.MustCompile(`^[A-Za-z0-9._-]{1,64}$`)
)

type Handler struct {
	driver          egress.Driver
	authorizer      AdminAuthorizer
	mutationLimiter *mutationRateLimiter
}

const killSwitchUnavailable = "unavailable"

// AdminAuthorizer verifies the caller using a trusted authentication layer.
// Implementations must not grant access based on caller-controlled forwarding
// headers. A nil error means the request is authorized.
type AdminAuthorizer interface {
	AuthorizeAdmin(*http.Request) error
}

type AdminAuthorizerFunc func(*http.Request) error

func (f AdminAuthorizerFunc) AuthorizeAdmin(r *http.Request) error { return f(r) }

var errAdminDenied = errors.New("admin access denied")

type denyAdmin struct{}

func (denyAdmin) AuthorizeAdmin(*http.Request) error { return errAdminDenied }

func NewHandler(driver egress.Driver) http.Handler {
	return NewHandlerWithAuthorizer(driver, nil)
}

// NewHandlerWithAuthorizer builds the API with an explicit admin policy.
// Passing nil denies admin routes and requests for unknown routes; health
// endpoints are intentionally public and handled before this policy.
func NewHandlerWithAuthorizer(driver egress.Driver, authorizer AdminAuthorizer) http.Handler {
	if authorizer == nil {
		authorizer = denyAdmin{}
	}
	return &Handler{driver: driver, authorizer: authorizer, mutationLimiter: newMutationRateLimiter(30, time.Minute)}
}

type statusResponse struct {
	Driver        string       `json:"driver"`
	KillSwitch    string       `json:"kill_switch"`
	EgressReady   bool         `json:"egress_ready"`
	ActiveNode    *egress.Node `json:"active_node"`
	WalletBalance *uint64      `json:"wallet_balance_udvpn"`
	ActivePeers   int          `json:"active_peers"`
}

type connectResponse struct {
	Driver      string      `json:"driver"`
	State       string      `json:"state"`
	KillSwitch  string      `json:"kill_switch"`
	EgressReady bool        `json:"egress_ready"`
	Node        egress.Node `json:"node"`
}

type errorResponse struct {
	Error string `json:"error"`
}

func (h *Handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if r.URL.Path == "/healthz" {
		if !method(w, r, http.MethodGet) {
			return
		}
		if rejectUnexpectedQuery(w, r) {
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
		return
	}
	if r.URL.Path == "/readyz" {
		if !method(w, r, http.MethodGet) {
			return
		}
		if rejectUnexpectedQuery(w, r) {
			return
		}
		_, err := h.driver.Current(r.Context())
		if err != nil {
			writeError(w, http.StatusServiceUnavailable, "not_ready")
			return
		}
		// Readiness only reports that the driver responds. This build has no
		// verified egress route or system kill-switch implementation.
		writeJSON(w, http.StatusOK, map[string]any{"status": "ready", "egress_ready": false})
		return
	}

	if err := h.authorizer.AuthorizeAdmin(r); err != nil {
		// Do not return or log verifier errors: they can contain identity details.
		writeError(w, http.StatusUnauthorized, "admin_auth_required")
		return
	}
	if isMutationRoute(r) && !h.mutationLimiter.allow(clientIP(r.RemoteAddr), time.Now()) {
		writeError(w, http.StatusTooManyRequests, "rate_limited")
		return
	}
	if r.URL.Path == basePath+"/status" {
		if !method(w, r, http.MethodGet) {
			return
		}
		if rejectUnexpectedQuery(w, r) {
			return
		}
		h.status(w, r)
		return
	}
	if r.URL.Path == basePath+"/sentinel/nodes" {
		if !method(w, r, http.MethodGet) {
			return
		}
		h.nodes(w, r)
		return
	}
	if r.URL.Path == basePath+"/sentinel/connect" {
		if !method(w, r, http.MethodPost) {
			return
		}
		if rejectUnexpectedQuery(w, r) {
			return
		}
		h.connect(w, r)
		return
	}
	if r.URL.Path == basePath+"/sentinel/disconnect" {
		if !method(w, r, http.MethodPost) {
			return
		}
		if rejectUnexpectedQuery(w, r) {
			return
		}
		if err := h.driver.Disconnect(r.Context()); err != nil {
			writeError(w, http.StatusBadGateway, "driver_error")
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"state": "disconnected", "kill_switch": killSwitchUnavailable})
		return
	}
	writeError(w, http.StatusNotFound, "not_found")
}

func isMutationRoute(r *http.Request) bool {
	return r.Method == http.MethodPost &&
		(r.URL.Path == basePath+"/sentinel/connect" || r.URL.Path == basePath+"/sentinel/disconnect")
}

func clientIP(remoteAddr string) string {
	host, _, err := net.SplitHostPort(remoteAddr)
	if err != nil {
		return "unknown"
	}
	parsed := net.ParseIP(host)
	if parsed == nil {
		return "unknown"
	}
	return parsed.String()
}

func (h *Handler) status(w http.ResponseWriter, r *http.Request) {
	_, err := h.driver.Current(r.Context())
	if err != nil {
		writeError(w, http.StatusBadGateway, "driver_error")
		return
	}
	response := statusResponse{
		Driver:        driverName(h.driver),
		KillSwitch:    killSwitchUnavailable,
		EgressReady:   false,
		ActiveNode:    nil,
		WalletBalance: nil,
		ActivePeers:   0,
	}
	// This server has no verified route probe or system firewall controller.
	// Driver readiness alone is not evidence that egress is safely tunneled,
	// so status does not expose a selected node as an active route.
	writeJSON(w, http.StatusOK, response)
}

func (h *Handler) nodes(w http.ResponseWriter, r *http.Request) {
	filter, code := parseNodeFilter(r.URL.RawQuery)
	if code != "" {
		writeError(w, http.StatusBadRequest, code)
		return
	}

	if filter.Country != "" && !countryPattern.MatchString(filter.Country) {
		writeError(w, http.StatusBadRequest, "invalid_country")
		return
	}
	if !validProtocol(filter.Protocol) && filter.Protocol != "" {
		writeError(w, http.StatusBadRequest, "invalid_protocol")
		return
	}
	nodes, err := h.driver.Nodes(r.Context(), filter)
	if err != nil {
		writeError(w, http.StatusBadGateway, "driver_error")
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"nodes": nodes, "driver": driverName(h.driver), "simulated": driverName(h.driver) == "mock"})
}

// parseNodeFilter accepts only the API's canonical, unescaped query syntax.
// Values and keys in this filter are restricted to ASCII letters, digits and
// underscores, so percent-escapes and '+' encoding have no valid use here.
func parseNodeFilter(rawQuery string) (egress.NodeFilter, string) {
	if strings.ContainsAny(rawQuery, "%+") {
		return egress.NodeFilter{}, "invalid_query"
	}
	if rawQuery != "" {
		for _, pair := range strings.Split(rawQuery, "&") {
			if pair == "" {
				return egress.NodeFilter{}, "invalid_query"
			}
		}
	}
	query, err := url.ParseQuery(rawQuery)
	if err != nil {
		return egress.NodeFilter{}, "invalid_query"
	}

	keys := make([]string, 0, len(query))
	for key := range query {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	for _, key := range keys {
		if len(query[key]) != 1 {
			return egress.NodeFilter{}, "duplicate_filter"
		}
		if key != "country" && key != "proto" && key != "max_price_udvpn" {
			return egress.NodeFilter{}, "invalid_filter"
		}
		if query[key][0] == "" {
			return egress.NodeFilter{}, "invalid_filter"
		}
	}

	filter := egress.NodeFilter{Country: query.Get("country"), Protocol: egress.Protocol(query.Get("proto"))}
	if raw := query.Get("max_price_udvpn"); raw != "" {
		price, err := strconv.ParseUint(raw, 10, 64)
		if err != nil {
			return egress.NodeFilter{}, "invalid_max_price"
		}
		filter.MaxPriceUDVPN = &price
	}
	return filter, ""
}

func rejectUnexpectedQuery(w http.ResponseWriter, r *http.Request) bool {
	if r.URL.RawQuery == "" {
		return false
	}
	if strings.ContainsAny(r.URL.RawQuery, "%+") {
		writeError(w, http.StatusBadRequest, "invalid_query")
		return true
	}
	if _, err := url.ParseQuery(r.URL.RawQuery); err != nil {
		writeError(w, http.StatusBadRequest, "invalid_query")
		return true
	}
	writeError(w, http.StatusBadRequest, "invalid_filter")
	return true
}

func validJSONContentType(r *http.Request) bool {
	values := r.Header.Values("Content-Type")
	if len(values) != 1 {
		return false
	}
	mediaType, params, err := mime.ParseMediaType(values[0])
	if err != nil || !strings.EqualFold(mediaType, "application/json") {
		return false
	}
	for key, value := range params {
		if !strings.EqualFold(key, "charset") || !strings.EqualFold(value, "utf-8") {
			return false
		}
	}
	return true
}

func (h *Handler) connect(w http.ResponseWriter, r *http.Request) {
	if !validJSONContentType(r) {
		writeError(w, http.StatusUnsupportedMediaType, "unsupported_media_type")
		return
	}
	var request struct {
		NodeID        string  `json:"node_id"`
		AutoBest      bool    `json:"auto_best"`
		Country       string  `json:"country"`
		Protocol      string  `json:"proto"`
		MaxPriceUDVPN *uint64 `json:"max_price_udvpn"`
	}
	if err := decodeJSON(w, r, &request); err != nil {
		var tooLarge *http.MaxBytesError
		if errors.As(err, &tooLarge) {
			writeError(w, http.StatusRequestEntityTooLarge, "body_too_large")
			return
		}
		writeError(w, http.StatusBadRequest, "invalid_json")
		return
	}
	if (request.NodeID == "") == !request.AutoBest {
		writeError(w, http.StatusBadRequest, "choose_node_or_auto_best")
		return
	}
	if request.NodeID != "" && !nodeIDPattern.MatchString(request.NodeID) {
		writeError(w, http.StatusBadRequest, "invalid_node_id")
		return
	}
	if request.Country != "" && !countryPattern.MatchString(request.Country) {
		writeError(w, http.StatusBadRequest, "invalid_country")
		return
	}
	protocol := egress.Protocol(request.Protocol)
	if protocol != "" && !validProtocol(protocol) {
		writeError(w, http.StatusBadRequest, "invalid_protocol")
		return
	}
	connection, err := h.driver.Connect(r.Context(), egress.ConnectRequest{
		NodeID: request.NodeID, AutoBest: request.AutoBest, Country: request.Country,
		Protocol: protocol, MaxPriceUDVPN: request.MaxPriceUDVPN,
	})
	if err != nil {
		if errors.Is(err, egress.ErrNodeNotFound) {
			writeError(w, http.StatusUnprocessableEntity, "node_not_found")
			return
		}
		writeError(w, http.StatusBadGateway, "driver_error")
		return
	}
	state := "selected_mock"
	writeJSON(w, http.StatusAccepted, connectResponse{
		Driver: driverName(h.driver), State: state, KillSwitch: killSwitchUnavailable,
		EgressReady: false, Node: connection.Node,
	})
}

func decodeJSON(w http.ResponseWriter, r *http.Request, destination any) error {
	if r.Body == nil {
		return errors.New("missing body")
	}
	body, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxRequestBytes))
	if err != nil {
		return err
	}
	if err := validateJSONRequestObject(body); err != nil {
		return err
	}
	decoder := json.NewDecoder(bytes.NewReader(body))
	decoder.DisallowUnknownFields()
	if err := decoder.Decode(destination); err != nil {
		return err
	}
	var trailing any
	if err := decoder.Decode(&trailing); errors.Is(err, io.EOF) {
		return nil
	} else if err != nil {
		return err
	} else {
		return errors.New("trailing json")
	}
}

func validateJSONRequestObject(body []byte) error {
	decoder := json.NewDecoder(bytes.NewReader(body))
	opening, err := decoder.Token()
	if err != nil {
		return err
	}
	if opening != json.Delim('{') {
		return errors.New("request JSON must be an object")
	}
	if err := consumeJSONObject(decoder); err != nil {
		return err
	}
	if _, err := decoder.Token(); !errors.Is(err, io.EOF) {
		if err != nil {
			return err
		}
		return errors.New("trailing JSON value")
	}
	return nil
}

// consumeJSONObject checks member names before encoding/json can apply its
// last-value-wins behavior to duplicate keys.
func consumeJSONObject(decoder *json.Decoder) error {
	seen := make(map[string]struct{})
	for decoder.More() {
		token, err := decoder.Token()
		if err != nil {
			return err
		}
		key, ok := token.(string)
		if !ok {
			return errors.New("JSON object member name must be a string")
		}
		if _, duplicate := seen[key]; duplicate {
			return errors.New("duplicate JSON object member")
		}
		seen[key] = struct{}{}
		if err := consumeJSONValue(decoder); err != nil {
			return err
		}
	}
	closing, err := decoder.Token()
	if err != nil {
		return err
	}
	if closing != json.Delim('}') {
		return errors.New("unterminated JSON object")
	}
	return nil
}

func consumeJSONValue(decoder *json.Decoder) error {
	token, err := decoder.Token()
	if err != nil {
		return err
	}
	delim, isDelimiter := token.(json.Delim)
	if !isDelimiter {
		return nil
	}
	switch delim {
	case '{':
		return consumeJSONObject(decoder)
	case '[':
		for decoder.More() {
			if err := consumeJSONValue(decoder); err != nil {
				return err
			}
		}
		closing, err := decoder.Token()
		if err != nil {
			return err
		}
		if closing != json.Delim(']') {
			return errors.New("unterminated JSON array")
		}
		return nil
	default:
		return errors.New("unexpected JSON delimiter")
	}
}

func validProtocol(protocol egress.Protocol) bool {
	return protocol == egress.ProtocolV2Ray || protocol == egress.ProtocolWireGuard
}

func driverName(driver egress.Driver) string {
	if _, ok := driver.(*egress.MockDriver); ok {
		return "mock"
	}
	return "sentinel-adapter"
}

func method(w http.ResponseWriter, r *http.Request, expected string) bool {
	if r.Method == expected {
		return true
	}
	w.Header().Set("Allow", expected)
	writeError(w, http.StatusMethodNotAllowed, "method_not_allowed")
	return false
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, errorResponse{Error: strings.TrimSpace(message)})
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
