package egress

import (
	"context"
	"errors"
	"sort"
	"sync"
)

var ErrNodeNotFound = errors.New("mock node does not match the requested filters")

// MockDriver provides deterministic local behavior and never opens a tunnel.
// Its connections are always marked Ready=false.
type MockDriver struct {
	mu      sync.RWMutex
	nodes   []Node
	current *Connection
}

func NewMockDriver() *MockDriver {
	return &MockDriver{nodes: []Node{
		{ID: "mock-ch-v2ray", Country: "CH", Protocol: ProtocolV2Ray, LatencyMS: 31, BandwidthMbps: 120, PriceUDVPN: 10},
		{ID: "mock-de-v2ray", Country: "DE", Protocol: ProtocolV2Ray, LatencyMS: 24, BandwidthMbps: 150, PriceUDVPN: 12},
		{ID: "mock-ch-wireguard", Country: "CH", Protocol: ProtocolWireGuard, LatencyMS: 28, BandwidthMbps: 180, PriceUDVPN: 15},
	}}
}

func (d *MockDriver) Nodes(ctx context.Context, filter NodeFilter) ([]Node, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}

	d.mu.RLock()
	defer d.mu.RUnlock()
	if err := ctx.Err(); err != nil {
		return nil, err
	}

	result := make([]Node, 0, len(d.nodes))
	for _, node := range d.nodes {
		if filter.Country != "" && node.Country != filter.Country {
			continue
		}
		if filter.Protocol != "" && node.Protocol != filter.Protocol {
			continue
		}
		if filter.MaxPriceUDVPN != nil && node.PriceUDVPN > *filter.MaxPriceUDVPN {
			continue
		}
		result = append(result, node)
	}
	// The master lists latency, bandwidth, and price as ranking signals.
	// Use lower latency, then higher bandwidth, then lower price; the stable
	// node ID tie-breaker keeps results reproducible for identical fixtures.
	sort.Slice(result, func(i, j int) bool {
		if result[i].LatencyMS != result[j].LatencyMS {
			return result[i].LatencyMS < result[j].LatencyMS
		}
		if result[i].BandwidthMbps != result[j].BandwidthMbps {
			return result[i].BandwidthMbps > result[j].BandwidthMbps
		}
		if result[i].PriceUDVPN != result[j].PriceUDVPN {
			return result[i].PriceUDVPN < result[j].PriceUDVPN
		}
		return result[i].ID < result[j].ID
	})
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return result, nil
}

func (d *MockDriver) Connect(ctx context.Context, request ConnectRequest) (Connection, error) {
	nodes, err := d.Nodes(ctx, NodeFilter{
		Country: request.Country, Protocol: request.Protocol, MaxPriceUDVPN: request.MaxPriceUDVPN,
	})
	if err != nil {
		return Connection{}, err
	}
	var selected *Node
	for i := range nodes {
		if request.NodeID == "" || nodes[i].ID == request.NodeID {
			selected = &nodes[i]
			break
		}
	}
	if selected == nil {
		return Connection{}, ErrNodeNotFound
	}
	if err := ctx.Err(); err != nil {
		return Connection{}, err
	}
	connection := Connection{Node: *selected, Ready: false}
	d.mu.Lock()
	defer d.mu.Unlock()
	if err := ctx.Err(); err != nil {
		return Connection{}, err
	}
	d.current = &connection
	return connection, nil
}

func (d *MockDriver) Disconnect(ctx context.Context) error {
	if err := ctx.Err(); err != nil {
		return err
	}

	d.mu.Lock()
	defer d.mu.Unlock()
	if err := ctx.Err(); err != nil {
		return err
	}
	d.current = nil
	return nil
}

func (d *MockDriver) Current(ctx context.Context) (*Connection, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}

	d.mu.RLock()
	defer d.mu.RUnlock()
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	if d.current == nil {
		return nil, nil
	}
	copy := *d.current
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return &copy, nil
}
