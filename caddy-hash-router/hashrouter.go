// Package hashrouter provides a Caddy HTTP handler that routes requests to
// localhost backends based on a deterministic hash of the request's subdomain.
//
// Given a request to "cool-feature.shmeppy.localhost", it extracts the subdomain
// "cool-feature", computes djb2("cool-feature"), maps that to a port in a
// configured range, and reverse-proxies to 127.0.0.1:{port}.
//
// This makes the routing layer completely stateless — no per-worktree config
// files, no reloads, no stale state. A request to a worktree with no running
// server simply gets a 502.
package hashrouter

import (
	"crypto/tls"
	"fmt"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strings"

	"github.com/caddyserver/caddy/v2"
	"github.com/caddyserver/caddy/v2/modules/caddyhttp"
)

func init() {
	caddy.RegisterModule(HashRouter{})
}

// HashRouter implements a Caddy HTTP handler that routes based on subdomain hashing.
type HashRouter struct {
	// Domain is the base domain (e.g., "shmeppy.localhost").
	// Requests to *.shmeppy.localhost are routed based on the subdomain.
	Domain string `json:"domain"`

	// DefaultPort is used when the request hits the bare domain (no subdomain).
	DefaultPort int `json:"default_port,omitempty"`

	// Services defines the routing rules. Each service has a port range and
	// optional prefix for subdomain matching.
	Services []ServiceConfig `json:"services"`
}

// ServiceConfig defines a routing rule for one type of service.
type ServiceConfig struct {
	// Name identifies this service (e.g., "app", "vt", "sb").
	Name string `json:"name"`

	// Prefix, if set, is stripped from the subdomain before hashing.
	// For example, prefix "vt-" means "vt-cool-feature.shmeppy.localhost"
	// routes to the visual test service for worktree "cool-feature".
	Prefix string `json:"prefix,omitempty"`

	// RangeMin and RangeMax define the port range (inclusive).
	RangeMin int `json:"range_min"`
	RangeMax int `json:"range_max"`

	// Step, if set, allocates ports in steps within the range.
	// For example, step=3 with range 10000-27999 gives base ports
	// 10000, 10003, 10006, etc. The service uses base+0.
	Step int `json:"step,omitempty"`

	// Offset is added to the base port when step > 0.
	// For example, with step=3 and offset=0, port = base.
	// With step=3 and offset=2, port = base + 2.
	Offset int `json:"offset,omitempty"`

	// BackendTLS, if true, proxies to the backend over HTTPS with
	// certificate verification disabled (for self-signed dev certs).
	BackendTLS bool `json:"backend_tls,omitempty"`
}

// CaddyModule returns the Caddy module information.
func (HashRouter) CaddyModule() caddy.ModuleInfo {
	return caddy.ModuleInfo{
		ID:  "http.handlers.hash_router",
		New: func() caddy.Module { return new(HashRouter) },
	}
}

// Validate ensures the configuration is valid.
func (h *HashRouter) Validate() error {
	if h.Domain == "" {
		return fmt.Errorf("domain is required")
	}
	for _, s := range h.Services {
		if s.Name == "" {
			return fmt.Errorf("service name is required")
		}
		if s.RangeMin <= 0 || s.RangeMax <= 0 || s.RangeMin > s.RangeMax {
			return fmt.Errorf("service %q: invalid port range [%d, %d]", s.Name, s.RangeMin, s.RangeMax)
		}
	}
	return nil
}

// ServeHTTP handles the request by computing the target port from the subdomain.
func (h HashRouter) ServeHTTP(w http.ResponseWriter, r *http.Request, next caddyhttp.Handler) error {
	host := r.Host
	// Strip port if present
	if colonIdx := strings.LastIndex(host, ":"); colonIdx != -1 {
		host = host[:colonIdx]
	}

	// Check if this request is for our domain
	if !strings.HasSuffix(host, "."+h.Domain) && host != h.Domain {
		return next.ServeHTTP(w, r)
	}

	// Bare domain → default port
	if host == h.Domain {
		if h.DefaultPort <= 0 {
			http.Error(w, "no default port configured", http.StatusBadGateway)
			return nil
		}
		return h.proxy(w, r, h.DefaultPort, false)
	}

	// Extract subdomain: everything before ".{domain}"
	subdomain := strings.TrimSuffix(host, "."+h.Domain)

	// Match against services (check prefixed services first)
	for _, svc := range h.Services {
		if svc.Prefix == "" {
			continue
		}
		if strings.HasPrefix(subdomain, svc.Prefix) {
			name := strings.TrimPrefix(subdomain, svc.Prefix)
			if name == "" {
				continue
			}
			port := computePort(name, svc)
			return h.proxy(w, r, port, svc.BackendTLS)
		}
	}

	// Fall back to the first service with no prefix
	for _, svc := range h.Services {
		if svc.Prefix == "" {
			port := computePort(subdomain, svc)
			return h.proxy(w, r, port, svc.BackendTLS)
		}
	}

	http.Error(w, "no matching service", http.StatusBadGateway)
	return nil
}

// djb2 computes the djb2 hash of a string. This must produce identical output
// to the JavaScript implementation:
//
//	let h=5381;for(const c of s)h=((h<<5)+h+c.charCodeAt(0))>>>0;
//
// and the bash implementation in scripts/djb2.sh.
func djb2(s string) uint32 {
	h := uint32(5381)
	for _, c := range []byte(s) {
		h = (h << 5) + h + uint32(c)
	}
	return h
}

// computePort maps a worktree name to a port using djb2 hashing.
func computePort(name string, svc ServiceConfig) int {
	hash := djb2(name)
	if svc.Step > 0 {
		slots := uint32((svc.RangeMax - svc.RangeMin + 1) / svc.Step)
		base := svc.RangeMin + int(hash%slots)*svc.Step
		return base + svc.Offset
	}
	portRange := uint32(svc.RangeMax - svc.RangeMin + 1)
	return svc.RangeMin + int(hash%portRange)
}

func (h HashRouter) proxy(w http.ResponseWriter, r *http.Request, port int, backendTLS bool) error {
	scheme := "http"
	if backendTLS {
		scheme = "https"
	}

	target, _ := url.Parse(fmt.Sprintf("%s://127.0.0.1:%d", scheme, port))
	proxy := httputil.NewSingleHostReverseProxy(target)

	if backendTLS {
		proxy.Transport = &http.Transport{
			TLSClientConfig: &tls.Config{
				InsecureSkipVerify: true,
				ServerName:         "localhost",
			},
		}
	}

	// Rewrite the Host header so the backend sees localhost:{port}
	originalDirector := proxy.Director
	proxy.Director = func(req *http.Request) {
		originalDirector(req)
		req.Host = fmt.Sprintf("localhost:%d", port)
	}

	proxy.ServeHTTP(w, r)
	return nil
}

// Interface guards
var (
	_ caddy.Module                = (*HashRouter)(nil)
	_ caddy.Validator             = (*HashRouter)(nil)
	_ caddyhttp.MiddlewareHandler = (*HashRouter)(nil)
)

