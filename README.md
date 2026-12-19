# RouteLens

A native macOS 14+ menu bar app and standalone CLI toolkit for inspecting local network architecture, TUN/proxy split-routing, multi-source public IP exits, and end-to-end domain network paths.

## Capabilities

### 1. Local Network & Public Egress (`tools/net-env` + App Tab 1)

- **Public Egress Overview**: Concurrently queries 6 independent IPv4 sources across domestic (`IPIP.net`, `Upai`) and global (`ipinfo.io`, `ipwho.is`, `ipify IPv4`, `FreeIPAPI`) perspectives, automatically classifying split-routing vs unified egress with region and ISP/ASN details.
- **TUN, Proxy & Route Policy**: Detects active `utun*` virtual interfaces, owning app and proxy/VPN kernel (`mihomo`, `Clash`, `sing-box`, `Surge`, `Tailscale`, `WireGuard`, etc.), public vs RFC 1918 route takeover policy, system/environment proxies, and custom `/etc/hosts` mappings.
- **LAN & DNS**: Displays active physical interface, LAN IPv4/IPv6, CIDR, default gateway, system DNS servers, and search domains.

### 2. Domain Path Dissector (`tools/trace-domain` + App Tab 2)

Inspects one or more domains or URLs in parallel and renders both a visual end-to-end pipeline and an 8-dimension breakdown:

- Public DNS (AliDNS & Google HTTPS DoH) vs local system DNS (detects split-DNS hijacking, Fake-IP, and `/etc/hosts` overrides)
- Local proxy / TUN capture and `DIRECT` vs `PROXY` inference
- Intranet and external route hops
- Egress IP, region, and ISP
- Measured latency (`Ping`, `Connect`, `TLS`, `TTFB`) and HTTP status
- CDN vendor, POP location, cache status, and origin server
- TLS certificate issuer and L4 SNI passthrough vs MITM check
- One-click copy for Markdown comparison tables and Mermaid flowcharts

## Standalone CLI Usage

Requires macOS with system Python 3.9+. Install `net-env` and `trace-domain` into `~/.local/bin`:

```sh
./tools/install.sh
```

Or run directly from the repository:

```sh
./tools/net-env
./tools/net-env --markdown
./tools/trace-domain example.com cdn.example.com
./tools/trace-domain example.com cdn.example.com --markdown --mermaid
```

See [tools/README.md](tools/README.md) for full CLI options and uninstall instructions.

## Build from source

Requires macOS 14 or later and Swift 6 (Xcode Command Line Tools). No third-party packages are required.

```sh
python3 scripts/check-cases.py
bash scripts/test.sh
bash scripts/build-app.sh
open 'dist/RouteLens.app'
```

`scripts/build-app.sh` bundles `tools/` into `dist/RouteLens.app/Contents/Resources/tools/` so the packaged app runs self-contained from `/Applications/RouteLens.app`. Local builds are signed ad hoc without Apple notarization.

## Documentation

- [Product specification](docs/product/spec.md)
- [Architecture](docs/design/architecture.md)
- [Testing guide](docs/engineering/testing/guide.md)
- [CLI tools](tools/README.md)

## Feedback and contributions

- Report bugs or suggest features in [Issues](https://github.com/highestop/route-lens/issues). Use only sample data in screenshots and diagnostic output.
- The source is published for reference. Pull requests from outside the project aren't accepted.

## License

RouteLens is released under the [MIT License](LICENSE). Icon assets include [Lucide Icons](Resources/AppIcon/LICENSE.txt) under the ISC License.
