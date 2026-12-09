package egress

import "context"

type Protocol string

const (
	ProtocolV2Ray     Protocol = "v2ray"
	ProtocolWireGuard Protocol = "wireguard"
)

type Node struct {
	ID            string   `json:"id"`
	Country       string   `json:"country"`
	Protocol      Protocol `json:"protocol"`
	LatencyMS     int      `json:"latency_ms"`
	BandwidthMbps int      `json:"bandwidth_mbps"`
	PriceUDVPN    uint64   `json:"price_udvpn"`
}

type NodeFilter struct {
	Country       string
	Protocol      Protocol
	MaxPriceUDVPN *uint64
}

type ConnectRequest struct {
	NodeID        string
	AutoBest      bool
	Country       string
	Protocol      Protocol
	MaxPriceUDVPN *uint64
}

// Connection is an in-memory selection. A non-ready connection must never be
// treated as a usable egress path by the caller.
type Connection struct {
	Node  Node
	Ready bool
}

// Driver is the narrow lifecycle boundary for future Sentinel adapters.
// Production implementations must not report Ready until the tunnel and its
// fail-closed routing have both been verified.
type Driver interface {
	Nodes(context.Context, NodeFilter) ([]Node, error)
	Connect(context.Context, ConnectRequest) (Connection, error)
	Disconnect(context.Context) error
	Current(context.Context) (*Connection, error)
}
