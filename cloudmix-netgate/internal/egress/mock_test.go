package egress

import (
	"context"
	"errors"
	"reflect"
	"testing"
)

func testDriver(nodes ...Node) *MockDriver {
	return &MockDriver{nodes: append([]Node(nil), nodes...)}
}

func TestNodesSortByLatencyBandwidthPriceAndID(t *testing.T) {
	driver := testDriver(
		Node{ID: "z", LatencyMS: 10, BandwidthMbps: 10, PriceUDVPN: 1},
		Node{ID: "c", LatencyMS: 10, BandwidthMbps: 20, PriceUDVPN: 50},
		Node{ID: "b", LatencyMS: 10, BandwidthMbps: 20, PriceUDVPN: 10},
		Node{ID: "a", LatencyMS: 10, BandwidthMbps: 20, PriceUDVPN: 10},
		Node{ID: "fast-bandwidth-but-slower", LatencyMS: 20, BandwidthMbps: 100, PriceUDVPN: 0},
	)

	nodes, err := driver.Nodes(context.Background(), NodeFilter{})
	if err != nil {
		t.Fatalf("Nodes() error = %v", err)
	}

	got := make([]string, len(nodes))
	for i, node := range nodes {
		got[i] = node.ID
	}
	want := []string{"a", "b", "c", "z", "fast-bandwidth-but-slower"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("node order = %v, want %v", got, want)
	}
}

func TestNodesAndConnectRespectFilters(t *testing.T) {
	driver := NewMockDriver()
	maxPrice := uint64(10)
	filter := NodeFilter{Country: "CH", Protocol: ProtocolV2Ray, MaxPriceUDVPN: &maxPrice}

	nodes, err := driver.Nodes(context.Background(), filter)
	if err != nil {
		t.Fatalf("Nodes() error = %v", err)
	}
	if len(nodes) != 1 || nodes[0].ID != "mock-ch-v2ray" {
		t.Fatalf("filtered nodes = %#v, want only mock-ch-v2ray", nodes)
	}

	connection, err := driver.Connect(context.Background(), ConnectRequest{
		NodeID: "mock-ch-v2ray", Country: "CH", Protocol: ProtocolV2Ray, MaxPriceUDVPN: &maxPrice,
	})
	if err != nil {
		t.Fatalf("Connect() error = %v", err)
	}
	if connection.Node.ID != "mock-ch-v2ray" {
		t.Fatalf("selected node = %q, want mock-ch-v2ray", connection.Node.ID)
	}

	_, err = driver.Connect(context.Background(), ConnectRequest{
		NodeID: "mock-de-v2ray", Country: "CH", Protocol: ProtocolV2Ray,
	})
	if !errors.Is(err, ErrNodeNotFound) {
		t.Fatalf("Connect() with a node outside its filters error = %v, want ErrNodeNotFound", err)
	}

	current, err := driver.Current(context.Background())
	if err != nil {
		t.Fatalf("Current() error = %v", err)
	}
	if current == nil || current.Node.ID != "mock-ch-v2ray" {
		t.Fatalf("failed selection changed current connection: %#v", current)
	}
}

func TestAutoBestUsesFilteredSortedNodesAndStaysClosed(t *testing.T) {
	driver := NewMockDriver()
	maxPrice := uint64(10)
	connection, err := driver.Connect(context.Background(), ConnectRequest{
		AutoBest: true, Country: "CH", Protocol: ProtocolV2Ray, MaxPriceUDVPN: &maxPrice,
	})
	if err != nil {
		t.Fatalf("Connect(auto-best) error = %v", err)
	}
	if connection.Node.ID != "mock-ch-v2ray" {
		t.Fatalf("auto-best node = %q, want mock-ch-v2ray", connection.Node.ID)
	}
	if connection.Ready {
		t.Fatal("mock connection unexpectedly reports egress ready")
	}

	current, err := driver.Current(context.Background())
	if err != nil {
		t.Fatalf("Current() error = %v", err)
	}
	if current == nil || current.Ready {
		t.Fatalf("current mock state must remain closed, got %#v", current)
	}
	current.Node.ID = "mutated-copy"
	current.Ready = true

	unchanged, err := driver.Current(context.Background())
	if err != nil {
		t.Fatalf("Current() after copy mutation error = %v", err)
	}
	if unchanged == nil || unchanged.Node.ID != "mock-ch-v2ray" || unchanged.Ready {
		t.Fatalf("Current() exposed mutable state: %#v", unchanged)
	}
}

func TestCanceledContextsDoNotReadOrMutateMockState(t *testing.T) {
	driver := NewMockDriver()
	want, err := driver.Connect(context.Background(), ConnectRequest{NodeID: "mock-ch-v2ray"})
	if err != nil {
		t.Fatalf("initial Connect() error = %v", err)
	}

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if _, err := driver.Nodes(ctx, NodeFilter{}); !errors.Is(err, context.Canceled) {
		t.Fatalf("Nodes(canceled) error = %v, want context.Canceled", err)
	}
	if _, err := driver.Connect(ctx, ConnectRequest{NodeID: "mock-de-v2ray"}); !errors.Is(err, context.Canceled) {
		t.Fatalf("Connect(canceled) error = %v, want context.Canceled", err)
	}
	if err := driver.Disconnect(ctx); !errors.Is(err, context.Canceled) {
		t.Fatalf("Disconnect(canceled) error = %v, want context.Canceled", err)
	}
	if _, err := driver.Current(ctx); !errors.Is(err, context.Canceled) {
		t.Fatalf("Current(canceled) error = %v, want context.Canceled", err)
	}

	current, err := driver.Current(context.Background())
	if err != nil {
		t.Fatalf("Current(background) error = %v", err)
	}
	if current == nil || current.Node.ID != want.Node.ID || current.Ready {
		t.Fatalf("canceled operations changed mock state: %#v", current)
	}
}

func TestDisconnectClearsMockSelection(t *testing.T) {
	driver := NewMockDriver()
	if _, err := driver.Connect(context.Background(), ConnectRequest{NodeID: "mock-ch-v2ray"}); err != nil {
		t.Fatalf("Connect() error = %v", err)
	}
	if err := driver.Disconnect(context.Background()); err != nil {
		t.Fatalf("Disconnect() error = %v", err)
	}
	current, err := driver.Current(context.Background())
	if err != nil {
		t.Fatalf("Current() error = %v", err)
	}
	if current != nil {
		t.Fatalf("current mock state after Disconnect() = %#v, want nil", current)
	}
}
