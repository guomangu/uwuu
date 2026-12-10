package httpapi

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"cloudmix-netgate/internal/egress"
)

func newTestHandler() http.Handler {
	return NewHandlerWithAuthorizer(egress.NewMockDriver(), AdminAuthorizerFunc(func(*http.Request) error { return nil }))
}

type readyTestDriver struct {
	node egress.Node
}

func (d readyTestDriver) Nodes(context.Context, egress.NodeFilter) ([]egress.Node, error) {
	return []egress.Node{d.node}, nil
}

func (d readyTestDriver) Connect(context.Context, egress.ConnectRequest) (egress.Connection, error) {
	return egress.Connection{Node: d.node, Ready: true}, nil
}

func (readyTestDriver) Disconnect(context.Context) error { return nil }

func (d readyTestDriver) Current(context.Context) (*egress.Connection, error) {
	return &egress.Connection{Node: d.node, Ready: true}, nil
}

func request(handler http.Handler, method, path, body string) *httptest.ResponseRecorder {
	contentType := ""
	if method == http.MethodPost && strings.HasSuffix(path, "/sentinel/connect") {
		contentType = "application/json"
	}
	return requestWithHeaders(handler, method, path, body, http.Header{"Content-Type": []string{contentType}})
}

func requestWithHeaders(handler http.Handler, method, path, body string, headers http.Header) *httptest.ResponseRecorder {
	recorder := httptest.NewRecorder()
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	req.Header = headers.Clone()
	handler.ServeHTTP(recorder, req)
	return recorder
}

func requestRawQuery(handler http.Handler, rawQuery string) *httptest.ResponseRecorder {
	recorder := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, basePath+"/sentinel/nodes", nil)
	req.URL.RawQuery = rawQuery
	handler.ServeHTTP(recorder, req)
	return recorder
}

func responseError(t *testing.T, response *httptest.ResponseRecorder) string {
	t.Helper()
	var body errorResponse
	if err := json.Unmarshal(response.Body.Bytes(), &body); err != nil {
		t.Fatalf("error response is not JSON: %v: %s", err, response.Body)
	}
	return body.Error
}

type countingDriver struct {
	egress.Driver
	nodesCalls      int
	connectCalls    int
	disconnectCalls int
	currentCalls    int
}

func (d *countingDriver) Nodes(ctx context.Context, filter egress.NodeFilter) ([]egress.Node, error) {
	d.nodesCalls++
	return d.Driver.Nodes(ctx, filter)
}

func (d *countingDriver) Connect(ctx context.Context, request egress.ConnectRequest) (egress.Connection, error) {
	d.connectCalls++
	return d.Driver.Connect(ctx, request)
}

func (d *countingDriver) Disconnect(ctx context.Context) error {
	d.disconnectCalls++
	return d.Driver.Disconnect(ctx)
}

func (d *countingDriver) Current(ctx context.Context) (*egress.Connection, error) {
	d.currentCalls++
	return d.Driver.Current(ctx)
}

type failingDriver struct{ err error }

func (d failingDriver) Nodes(context.Context, egress.NodeFilter) ([]egress.Node, error) {
	return nil, d.err
}

func (d failingDriver) Connect(context.Context, egress.ConnectRequest) (egress.Connection, error) {
	return egress.Connection{}, d.err
}

func (d failingDriver) Disconnect(context.Context) error { return d.err }

func (d failingDriver) Current(context.Context) (*egress.Connection, error) {
	return nil, d.err
}

func TestStatusStartsFailClosed(t *testing.T) {
	response := request(newTestHandler(), http.MethodGet, basePath+"/status", "")
	if response.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d: %s", response.Code, http.StatusOK, response.Body)
	}
	var got statusResponse
	if err := json.Unmarshal(response.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	if got.Driver != "mock" || got.KillSwitch != "unavailable" || got.EgressReady || got.ActiveNode != nil {
		t.Fatalf("unexpected initial status: %+v", got)
	}
}

func TestDriverReadinessDoesNotAssertVerifiedEgress(t *testing.T) {
	driver := readyTestDriver{node: egress.Node{ID: "test-node", Country: "CH", Protocol: egress.ProtocolV2Ray}}
	handler := NewHandlerWithAuthorizer(driver, AdminAuthorizerFunc(func(*http.Request) error { return nil }))

	ready := request(handler, http.MethodGet, "/readyz", "")
	if ready.Code != http.StatusOK || !strings.Contains(ready.Body.String(), `"egress_ready":false`) {
		t.Fatalf("driver readiness asserted egress: %d %s", ready.Code, ready.Body)
	}

	status := request(handler, http.MethodGet, basePath+"/status", "")
	if status.Code != http.StatusOK || !strings.Contains(status.Body.String(), `"kill_switch":"unavailable"`) || !strings.Contains(status.Body.String(), `"egress_ready":false`) {
		t.Fatalf("unverified driver reported a secure route: %d %s", status.Code, status.Body)
	}
}

func TestNodesFiltersAndRejectsInvalidFilters(t *testing.T) {
	handler := newTestHandler()
	response := request(handler, http.MethodGet, basePath+"/sentinel/nodes?country=CH&proto=v2ray", "")
	if response.Code != http.StatusOK || !strings.Contains(response.Body.String(), "mock-ch-v2ray") {
		t.Fatalf("filtered nodes response: %d %s", response.Code, response.Body)
	}
	response = request(handler, http.MethodGet, basePath+"/sentinel/nodes?country=ch", "")
	if response.Code != http.StatusBadRequest {
		t.Fatalf("invalid country status = %d, want 400", response.Code)
	}
	response = request(handler, http.MethodGet, basePath+"/sentinel/nodes?proto=unknown", "")
	if response.Code != http.StatusBadRequest {
		t.Fatalf("invalid protocol status = %d, want 400", response.Code)
	}
}

func TestConnectAndDisconnectRemainFailClosed(t *testing.T) {
	handler := newTestHandler()
	response := request(handler, http.MethodPost, basePath+"/sentinel/connect", `{"node_id":"mock-ch-v2ray"}`)
	if response.Code != http.StatusAccepted {
		t.Fatalf("connect status = %d, want 202: %s", response.Code, response.Body)
	}
	var connected connectResponse
	if err := json.Unmarshal(response.Body.Bytes(), &connected); err != nil {
		t.Fatal(err)
	}
	if connected.Driver != "mock" || connected.State != "selected_mock" || connected.KillSwitch != "unavailable" || connected.EgressReady {
		t.Fatalf("mock connect claimed an active egress: %+v", connected)
	}

	status := request(handler, http.MethodGet, basePath+"/status", "")
	if !strings.Contains(status.Body.String(), `"kill_switch":"unavailable"`) || !strings.Contains(status.Body.String(), `"egress_ready":false`) || !strings.Contains(status.Body.String(), `"active_node":null`) {
		t.Fatalf("status after mock connect is not fail-closed: %s", status.Body)
	}

	response = request(handler, http.MethodPost, basePath+"/sentinel/disconnect", "")
	if response.Code != http.StatusOK || !strings.Contains(response.Body.String(), `"kill_switch":"unavailable"`) {
		t.Fatalf("disconnect response: %d %s", response.Code, response.Body)
	}
	status = request(handler, http.MethodGet, basePath+"/status", "")
	if !strings.Contains(status.Body.String(), `"active_node":null`) {
		t.Fatalf("disconnect did not clear selected mock node: %s", status.Body)
	}
}

func TestConnectValidatesBodyAndNode(t *testing.T) {
	handler := newTestHandler()
	cases := []struct {
		name string
		body string
		want int
	}{
		{name: "neither selection mode", body: `{}`, want: http.StatusBadRequest},
		{name: "both selection modes", body: `{"node_id":"mock-ch-v2ray","auto_best":true}`, want: http.StatusBadRequest},
		{name: "unknown field", body: `{"node_id":"mock-ch-v2ray","wallet":"secret"}`, want: http.StatusBadRequest},
		{name: "invalid protocol", body: `{"auto_best":true,"proto":"openvpn"}`, want: http.StatusBadRequest},
		{name: "trailing JSON", body: `{"node_id":"mock-ch-v2ray"} {}`, want: http.StatusBadRequest},
		{name: "unknown mock node", body: `{"node_id":"not-a-node"}`, want: http.StatusUnprocessableEntity},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			response := request(handler, http.MethodPost, basePath+"/sentinel/connect", test.body)
			if response.Code != test.want {
				t.Fatalf("status = %d, want %d: %s", response.Code, test.want, response.Body)
			}
		})
	}
	response := request(handler, http.MethodPost, basePath+"/sentinel/connect", `{"node_id":"mock-ch-v2ray"}`+strings.Repeat(" ", maxRequestBytes+1))
	if response.Code != http.StatusRequestEntityTooLarge || responseError(t, response) != "body_too_large" {
		t.Fatalf("oversized request response = %d %s, want 413 body_too_large", response.Code, response.Body)
	}
}

func TestUnknownRouteAndWrongMethod(t *testing.T) {
	handler := newTestHandler()
	response := request(handler, http.MethodPost, basePath+"/status", "")
	if response.Code != http.StatusMethodNotAllowed || response.Header().Get("Allow") != http.MethodGet {
		t.Fatalf("wrong method response: %d, Allow=%q", response.Code, response.Header().Get("Allow"))
	}
	response = request(handler, http.MethodGet, basePath+"/not-implemented", "")
	if response.Code != http.StatusNotFound {
		t.Fatalf("unknown route status = %d, want 404", response.Code)
	}
}

func TestDefaultAuthorizerDeniesProtectedAndUnknownRoutes(t *testing.T) {
	handler := NewHandler(egress.NewMockDriver())
	for _, path := range []string{basePath + "/status", basePath + "/sentinel/connect", basePath + "/not-implemented"} {
		response := request(handler, http.MethodGet, path, "")
		if response.Code != http.StatusUnauthorized || !strings.Contains(response.Body.String(), `"error":"admin_auth_required"`) {
			t.Fatalf("default policy response for %s: %d %s", path, response.Code, response.Body)
		}
	}
}

func TestEveryAdminOperationRequiresAuthorization(t *testing.T) {
	handler := NewHandler(egress.NewMockDriver())
	cases := []struct {
		method string
		path   string
		body   string
	}{
		{method: http.MethodGet, path: basePath + "/status"},
		{method: http.MethodGet, path: basePath + "/sentinel/nodes"},
		{method: http.MethodPost, path: basePath + "/sentinel/connect", body: `{"node_id":"mock-ch-v2ray"}`},
		{method: http.MethodPost, path: basePath + "/sentinel/disconnect"},
	}
	for _, test := range cases {
		t.Run(test.method+" "+test.path, func(t *testing.T) {
			response := request(handler, test.method, test.path, test.body)
			if response.Code != http.StatusUnauthorized || responseError(t, response) != "admin_auth_required" {
				t.Fatalf("unauthenticated admin request = %d %s, want 401 admin_auth_required", response.Code, response.Body)
			}
			if response.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("unauthenticated admin response is cacheable: %v", response.Header())
			}
		})
	}
}

func TestBearerTokenAuthorizer(t *testing.T) {
	const token = "0123456789abcdef0123456789abcdef"
	authorizer, err := NewBearerTokenAuthorizer(token)
	if err != nil {
		t.Fatal(err)
	}
	handler := NewHandlerWithAuthorizer(egress.NewMockDriver(), authorizer)

	validHeaders := http.Header{"Authorization": []string{"Bearer " + token}}
	valid := requestWithHeaders(handler, http.MethodGet, basePath+"/status", "", validHeaders)
	if valid.Code != http.StatusOK {
		t.Fatalf("valid bearer token status = %d, want 200: %s", valid.Code, valid.Body)
	}

	for _, headers := range []http.Header{
		{},
		{"Authorization": []string{"Bearer 0123456789abcdef0123456789abcdeg"}},
		{"Authorization": []string{"Bearer " + token, "Bearer " + token}},
		{"Authorization": []string{"Basic " + token}},
	} {
		response := requestWithHeaders(handler, http.MethodGet, basePath+"/status", "", headers)
		if response.Code != http.StatusUnauthorized || responseError(t, response) != "admin_auth_required" {
			t.Errorf("invalid authorization = %d %s, want 401 admin_auth_required", response.Code, response.Body)
		}
		if strings.Contains(response.Body.String(), token) {
			t.Errorf("authorization response leaked the token")
		}
	}
}

func TestBearerTokenAuthorizerReadsBoundedSecretFile(t *testing.T) {
	const token = "0123456789abcdef0123456789abcdef"
	path := t.TempDir() + "/netgate-api-token"
	for _, lineEnding := range []string{"", "\n", "\r\n"} {
		if err := os.WriteFile(path, []byte(token+lineEnding), 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := NewBearerTokenAuthorizerFromFile(path); err != nil {
			t.Errorf("valid secret file with line ending %q was rejected: %v", lineEnding, err)
		}
	}
	for _, invalidSecret := range []string{"short\n", token + "\r", token + "\nextra"} {
		if err := os.WriteFile(path, []byte(invalidSecret), 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := NewBearerTokenAuthorizerFromFile(path); err == nil {
			t.Errorf("invalid secret file %q was accepted", invalidSecret)
		}
	}
}

func TestHealthEndpointsDoNotRequireAdminAuthorization(t *testing.T) {
	handler := NewHandler(egress.NewMockDriver())
	for _, path := range []string{"/healthz", "/readyz"} {
		response := request(handler, http.MethodGet, path, "")
		if response.Code != http.StatusOK {
			t.Errorf("GET %s status = %d, want 200: %s", path, response.Code, response.Body)
		}
		if response.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("GET %s is cacheable", path)
		}
	}
	ready := request(handler, http.MethodGet, "/readyz", "")
	if !strings.Contains(ready.Body.String(), `"egress_ready":false`) {
		t.Errorf("mock readiness claimed a live egress: %s", ready.Body)
	}
}

func TestReadinessFailsWhenDriverIsUnavailable(t *testing.T) {
	response := request(NewHandler(failingDriver{err: errors.New("private driver detail")}), http.MethodGet, "/readyz", "")
	if response.Code != http.StatusServiceUnavailable || responseError(t, response) != "not_ready" {
		t.Fatalf("readiness response = %d %s, want 503 not_ready", response.Code, response.Body)
	}
	if strings.Contains(response.Body.String(), "private driver detail") {
		t.Fatal("readiness leaked driver error details")
	}
}

func TestMutationRateLimitUsesSocketClientAddress(t *testing.T) {
	limiter := newMutationRateLimiter(2, time.Minute)
	handler := &Handler{
		driver:          egress.NewMockDriver(),
		authorizer:      AdminAuthorizerFunc(func(*http.Request) error { return nil }),
		mutationLimiter: limiter,
	}
	for i := 0; i < 2; i++ {
		response := request(handler, http.MethodPost, basePath+"/sentinel/disconnect", "")
		if response.Code != http.StatusOK {
			t.Fatalf("mutation %d status = %d, want 200", i+1, response.Code)
		}
	}
	response := request(handler, http.MethodPost, basePath+"/sentinel/disconnect", "")
	if response.Code != http.StatusTooManyRequests || responseError(t, response) != "rate_limited" {
		t.Fatalf("limited mutation = %d %s, want 429 rate_limited", response.Code, response.Body)
	}
	recorder := httptest.NewRecorder()
	request := httptest.NewRequest(http.MethodPost, basePath+"/sentinel/disconnect", nil)
	request.RemoteAddr = "192.0.2.2:1234"
	request.Header.Set("X-Forwarded-For", "192.0.2.1")
	handler.ServeHTTP(recorder, request)
	if recorder.Code != http.StatusOK {
		t.Fatalf("independent socket address with spoofed forwarding header was limited: %d %s", recorder.Code, recorder.Body)
	}
}

func TestMutationRateLimitCannotBeBypassedWithForwardedHeaders(t *testing.T) {
	handler := &Handler{
		driver:          egress.NewMockDriver(),
		authorizer:      AdminAuthorizerFunc(func(*http.Request) error { return nil }),
		mutationLimiter: newMutationRateLimiter(1, time.Minute),
	}
	for index, forwardedFor := range []string{"198.51.100.1", "203.0.113.8"} {
		recorder := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodPost, basePath+"/sentinel/disconnect", nil)
		req.RemoteAddr = "192.0.2.10:4321"
		req.Header.Set("X-Forwarded-For", forwardedFor)
		handler.ServeHTTP(recorder, req)

		if index == 0 && recorder.Code != http.StatusOK {
			t.Fatalf("first mutation status = %d, want 200: %s", recorder.Code, recorder.Body)
		}
		if index == 1 && (recorder.Code != http.StatusTooManyRequests || responseError(t, recorder) != "rate_limited") {
			t.Fatalf("forwarded address changed limiter identity: %d %s", recorder.Code, recorder.Body)
		}
	}
}

func TestMutationRateLimiterExpiresEntriesAndFailsClosedAtCapacity(t *testing.T) {
	start := time.Unix(1_800_000_000, 0)
	limiter := newMutationRateLimiter(1, time.Minute)
	if !limiter.allow("192.0.2.1", start) || limiter.allow("192.0.2.1", start.Add(time.Second)) {
		t.Fatal("rate limit did not allow exactly one request in the window")
	}
	if !limiter.allow("192.0.2.1", start.Add(time.Minute)) {
		t.Fatal("expired rate limit entry was not reset at the window boundary")
	}

	bounded := newMutationRateLimiter(1, time.Minute)
	for i := 0; i < maxTrackedRateLimitClients; i++ {
		client := fmt.Sprintf("192.0.2.%d", i+1)
		if !bounded.allow(client, start) {
			t.Fatalf("client %d was rejected before the tracking cap", i+1)
		}
	}
	if bounded.allow("198.51.100.1", start) {
		t.Fatal("new client was allowed after the bounded identity map filled")
	}
	if !bounded.allow("198.51.100.1", start.Add(time.Minute)) {
		t.Fatal("expired client identities were not reclaimed")
	}
}

func TestCallerSuppliedForwardingHeadersDoNotAuthenticate(t *testing.T) {
	handler := NewHandler(egress.NewMockDriver())
	recorder := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, basePath+"/status", nil)
	req.Header.Set("X-Admin", "true")
	req.Header.Set("X-Forwarded-User", "admin")
	handler.ServeHTTP(recorder, req)
	if recorder.Code != http.StatusUnauthorized {
		t.Fatalf("forwarding headers authenticated request: %d %s", recorder.Code, recorder.Body)
	}
}

func TestAuthorizerErrorsAreNotExposed(t *testing.T) {
	handler := NewHandlerWithAuthorizer(egress.NewMockDriver(), AdminAuthorizerFunc(func(*http.Request) error {
		return errors.New("private identity provider detail")
	}))
	response := request(handler, http.MethodGet, basePath+"/status", "")
	if response.Code != http.StatusUnauthorized || strings.Contains(response.Body.String(), "private identity") {
		t.Fatalf("authorizer error leaked: %d %s", response.Code, response.Body)
	}
}

func TestNodeQueryRejectsAmbiguousOrNonCanonicalValues(t *testing.T) {
	driver := &countingDriver{Driver: egress.NewMockDriver()}
	handler := NewHandlerWithAuthorizer(driver, AdminAuthorizerFunc(func(*http.Request) error { return nil }))
	cases := []struct {
		name    string
		query   string
		wantErr string
	}{
		{name: "duplicate country", query: "country=CH&country=DE", wantErr: "duplicate_filter"},
		{name: "empty leading pair", query: "&country=CH", wantErr: "invalid_query"},
		{name: "empty trailing pair", query: "country=CH&", wantErr: "invalid_query"},
		{name: "empty middle pair", query: "country=CH&&proto=v2ray", wantErr: "invalid_query"},
		{name: "duplicate protocol", query: "proto=v2ray&proto=wireguard", wantErr: "duplicate_filter"},
		{name: "unknown filter", query: "region=EU", wantErr: "invalid_filter"},
		{name: "empty country", query: "country=", wantErr: "invalid_filter"},
		{name: "bare country", query: "country", wantErr: "invalid_filter"},
		{name: "malformed escape", query: "country=%ZZ", wantErr: "invalid_query"},
		{name: "encoded key", query: "%63ountry=CH", wantErr: "invalid_query"},
		{name: "encoded value", query: "country=%43H", wantErr: "invalid_query"},
		{name: "plus encoding", query: "country=CH+", wantErr: "invalid_query"},
		{name: "invalid max price", query: "max_price_udvpn=-1", wantErr: "invalid_max_price"},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			response := requestRawQuery(handler, test.query)
			if response.Code != http.StatusBadRequest || responseError(t, response) != test.wantErr {
				t.Fatalf("response = %d %s, want 400 %s", response.Code, response.Body, test.wantErr)
			}
		})
	}
	if driver.nodesCalls != 0 {
		t.Fatalf("invalid queries reached the driver %d times", driver.nodesCalls)
	}
}

func TestRoutesWithoutFiltersRejectQueries(t *testing.T) {
	handler := newTestHandler()
	cases := []struct {
		method  string
		path    string
		body    string
		query   string
		wantErr string
	}{
		{http.MethodGet, basePath + "/status", "", "extra=1", "invalid_filter"},
		{http.MethodGet, basePath + "/status", "", "extra=%31", "invalid_query"},
		{http.MethodPost, basePath + "/sentinel/connect", `{"node_id":"mock-ch-v2ray"}`, "extra=1", "invalid_filter"},
		{http.MethodPost, basePath + "/sentinel/disconnect", "", "extra=1", "invalid_filter"},
	}
	for _, test := range cases {
		t.Run(test.method+" "+test.path+"?"+test.query, func(t *testing.T) {
			recorder := httptest.NewRecorder()
			req := httptest.NewRequest(test.method, test.path, strings.NewReader(test.body))
			req.URL.RawQuery = test.query
			if test.body != "" {
				req.Header.Set("Content-Type", "application/json")
			}
			handler.ServeHTTP(recorder, req)
			if recorder.Code != http.StatusBadRequest || responseError(t, recorder) != test.wantErr {
				t.Fatalf("response = %d %s, want 400 %s", recorder.Code, recorder.Body, test.wantErr)
			}
		})
	}
}

func TestConnectRequiresStrictJSONContentType(t *testing.T) {
	driver := &countingDriver{Driver: egress.NewMockDriver()}
	handler := NewHandlerWithAuthorizer(driver, AdminAuthorizerFunc(func(*http.Request) error { return nil }))
	body := `{"node_id":"mock-ch-v2ray"}`
	cases := []struct {
		name        string
		contentType []string
		wantStatus  int
	}{
		{name: "missing", contentType: nil, wantStatus: http.StatusUnsupportedMediaType},
		{name: "text", contentType: []string{"text/plain"}, wantStatus: http.StatusUnsupportedMediaType},
		{name: "unsupported charset", contentType: []string{"application/json; charset=utf-16"}, wantStatus: http.StatusUnsupportedMediaType},
		{name: "duplicate header", contentType: []string{"application/json", "application/json"}, wantStatus: http.StatusUnsupportedMediaType},
		{name: "json utf8", contentType: []string{"application/json; charset=utf-8"}, wantStatus: http.StatusAccepted},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			headers := make(http.Header)
			for _, value := range test.contentType {
				headers.Add("Content-Type", value)
			}
			response := requestWithHeaders(handler, http.MethodPost, basePath+"/sentinel/connect", body, headers)
			if response.Code != test.wantStatus {
				t.Fatalf("status = %d, want %d: %s", response.Code, test.wantStatus, response.Body)
			}
			if test.wantStatus == http.StatusUnsupportedMediaType && responseError(t, response) != "unsupported_media_type" {
				t.Fatalf("unexpected content type error: %s", response.Body)
			}
		})
	}
	if driver.connectCalls != 1 {
		t.Fatalf("connect called %d times, want only the valid UTF-8 request", driver.connectCalls)
	}
}

func TestConnectReturnsStableJSONErrorsWithoutCallingDriver(t *testing.T) {
	driver := &countingDriver{Driver: egress.NewMockDriver()}
	handler := NewHandlerWithAuthorizer(driver, AdminAuthorizerFunc(func(*http.Request) error { return nil }))
	cases := []struct {
		name       string
		body       string
		wantStatus int
		wantError  string
	}{
		{name: "empty body", body: "", wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "non-object JSON", body: `null`, wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "malformed JSON", body: "{", wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "duplicate JSON member", body: `{"node_id":"mock-ch-v2ray","node_id":"mock-de-v2ray"}`, wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "escaped duplicate JSON member", body: `{"node_id":"mock-ch-v2ray","\u006eode_id":"mock-de-v2ray"}`, wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "duplicate nested JSON member", body: `{"node_id":"mock-ch-v2ray","extra":{"x":1,"x":2}}`, wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "unknown field", body: `{"node_id":"mock-ch-v2ray","wallet":"secret"}`, wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "trailing JSON", body: `{"node_id":"mock-ch-v2ray"} {}`, wantStatus: http.StatusBadRequest, wantError: "invalid_json"},
		{name: "bad selection", body: `{}`, wantStatus: http.StatusBadRequest, wantError: "choose_node_or_auto_best"},
		{name: "invalid node id", body: `{"node_id":"not valid"}`, wantStatus: http.StatusBadRequest, wantError: "invalid_node_id"},
	}
	for _, test := range cases {
		t.Run(test.name, func(t *testing.T) {
			response := request(handler, http.MethodPost, basePath+"/sentinel/connect", test.body)
			if response.Code != test.wantStatus || responseError(t, response) != test.wantError {
				t.Fatalf("response = %d %s, want %d %s", response.Code, response.Body, test.wantStatus, test.wantError)
			}
		})
	}
	if driver.connectCalls != 0 {
		t.Fatalf("invalid requests reached driver Connect %d times", driver.connectCalls)
	}
}

func TestEveryResponseIsNoStoreAndJSON(t *testing.T) {
	handler := newTestHandler()
	cases := []struct {
		method string
		path   string
		body   string
	}{
		{http.MethodGet, basePath + "/status", ""},
		{http.MethodGet, basePath + "/sentinel/nodes", ""},
		{http.MethodPost, basePath + "/sentinel/connect", `{"node_id":"mock-ch-v2ray"}`},
		{http.MethodPost, basePath + "/sentinel/disconnect", ""},
		{http.MethodPost, basePath + "/status", ""}, // 405
		{http.MethodGet, basePath + "/unknown", ""}, // 404
	}
	for _, test := range cases {
		response := request(handler, test.method, test.path, test.body)
		if response.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("%s %s Cache-Control = %q", test.method, test.path, response.Header().Get("Cache-Control"))
		}
		if response.Header().Get("Content-Type") != "application/json; charset=utf-8" {
			t.Errorf("%s %s Content-Type = %q", test.method, test.path, response.Header().Get("Content-Type"))
		}
	}

	denied := request(NewHandler(egress.NewMockDriver()), http.MethodGet, basePath+"/status", "")
	if denied.Header().Get("Cache-Control") != "no-store" || denied.Header().Get("Content-Type") != "application/json; charset=utf-8" {
		t.Fatalf("authorization error lacks no-store JSON headers: %v", denied.Header())
	}
}

func TestAuthorizationRunsBeforeRouteOrMethodDispatch(t *testing.T) {
	calls := 0
	handler := NewHandlerWithAuthorizer(egress.NewMockDriver(), AdminAuthorizerFunc(func(*http.Request) error {
		calls++
		return errors.New("denied")
	}))
	response := request(handler, http.MethodPost, basePath+"/status", "")
	if response.Code != http.StatusUnauthorized || responseError(t, response) != "admin_auth_required" {
		t.Fatalf("unauthorized wrong-method request = %d %s", response.Code, response.Body)
	}
	if calls != 1 {
		t.Fatalf("authorizer called %d times, want 1", calls)
	}
}

func TestDriverErrorsAreStableAndNoStore(t *testing.T) {
	handler := NewHandlerWithAuthorizer(failingDriver{err: errors.New("private driver detail")}, AdminAuthorizerFunc(func(*http.Request) error { return nil }))
	cases := []struct {
		method string
		path   string
		body   string
	}{
		{http.MethodGet, basePath + "/status", ""},
		{http.MethodGet, basePath + "/sentinel/nodes", ""},
		{http.MethodPost, basePath + "/sentinel/connect", `{"node_id":"mock-ch-v2ray"}`},
		{http.MethodPost, basePath + "/sentinel/disconnect", ""},
	}
	for _, test := range cases {
		response := request(handler, test.method, test.path, test.body)
		if response.Code != http.StatusBadGateway || responseError(t, response) != "driver_error" {
			t.Errorf("response = %d %s, want 502 driver_error", response.Code, response.Body)
		}
		if strings.Contains(response.Body.String(), "private driver detail") || response.Header().Get("Cache-Control") != "no-store" {
			t.Errorf("driver error leaked details or was cacheable: %s %v", response.Body, response.Header())
		}
	}
}
