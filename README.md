<p align="center">
  <img src="Resources/AppIcon/RouteLens-1024.png" width="96" alt="RouteLens app icon">
</p>

<h1 align="center">RouteLens</h1>

<p align="center">
  <strong>See where your Mac’s traffic really goes.</strong><br>
  Inspect local routing, TUN/proxy split exits, and end-to-end domain paths — from your menu bar or terminal.
</p>

<p align="center">
  <a href="#get-started"><strong>Get started</strong></a> ·
  <a href="#standalone-cli">Standalone CLI</a> ·
  <a href="#privacy-and-external-endpoints">Privacy</a><br>
  macOS 14 or later · English and Simplified Chinese · Zero third-party dependencies
</p>

> [!NOTE]
> **No signed download yet.** Binary releases are on hold until builds are signed with an Apple Developer ID and notarized. Until then, [build the app from source](#build-from-source) or use the [standalone CLI](#standalone-cli).

<p align="center">
  <a href="docs/images/local-network.png"><img src="docs/images/local-network.png" width="560" alt="RouteLens Local Network tab showing split public egress IPs, active Fake-IP TUN routing policy, LAN IPv4/IPv6, gateway, DNS, and custom hosts using synthetic data"></a>
</p>

## Why RouteLens

When a Mac runs a VPN, TUN proxy, split DNS, or corporate network, answering simple questions — *"Which exit IP does this site see?"*, *"Is this domain routed direct or via proxy?"*, *"Why did DNS resolve to a private IP?"* — usually means juggling `ifconfig`, `scutil`, `route`, `dig`, `curl`, and `openssl`.

RouteLens brings those diagnostics together into one native menu bar panel and two zero-dependency CLI tools.

## What you get

### 1. Local Network & Public Egress

- **Multi-source public egress**: Concurrently probes 6 independent IPv4 sources across domestic (`IPIP.net`, `Upai`) and global (`ipinfo.io`, `ipwho.is`, `ipify IPv4`, `FreeIPAPI`) perspectives, automatically classifying unified vs split-routing exits with region and ISP/ASN details.
- **TUN, proxy & route policy**: Detects active `utun*` virtual interfaces, owning apps and proxy/VPN kernels (`mihomo`, `Clash`, `sing-box`, `Surge`, `Tailscale`, `WireGuard`, etc.), public vs RFC 1918 route takeover, system/environment proxies, and custom `/etc/hosts` entries.
- **LAN & DNS**: Surfaces active physical interface, LAN IPv4/IPv6, CIDR, default gateway, system DNS servers, and search domains.

### 2. Domain Path Dissector

Trace one or more domains or URLs in parallel and inspect an end-to-end pipeline across 8 dimensions:

<p align="center">
  <a href="docs/images/domain-trace.png"><img src="docs/images/domain-trace.png" width="560" alt="RouteLens Domain Trace tab showing a 4-stage visual pipeline and 8-dimension path breakdown for cdn.example.com using synthetic data"></a>
</p>

| Dimension | What RouteLens checks |
| --- | --- |
| Public DNS (DoH) | Real public resolution via AliDNS & Google HTTPS DoH (optional via `--no-doh`) |
| Local DNS | System resolution vs public DNS — flags Fake-IP, split-DNS hijacks, and `/etc/hosts` overrides |
| Proxy / TUN capture | Whether traffic enters a local proxy or `utun*` interface, and `DIRECT` vs `PROXY` inference |
| Route hops | Intranet and external traceroute hops when not intercepted by TUN |
| Public egress | Effective egress IP, location, and ISP / ASN |
| Latency & HTTP | Measured `Ping`, `Connect`, `TLS`, `TTFB`, and HTTP status |
| CDN & origin | CDN vendor, edge POP city, cache status, and backend origin server |
| TLS certificate | Certificate issuer and L4 SNI passthrough vs enterprise MITM check |

Export multi-domain comparisons as Markdown tables or Mermaid flowcharts in one click (or via `--markdown --mermaid`).

### Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘1` / `⌘2` | Switch between **Local Network** and **Domain Trace** |
| `⌘R` | Refresh local network diagnostics and current domain trace |
| `⌘F` | Focus the domain search field |
| `⌘Q` | Quit RouteLens |

## Get started

### Build from source

Requires macOS 14 or later and Swift 6 (Xcode Command Line Tools). No third-party packages are needed.

```sh
git clone https://github.com/highestop/route-lens.git
cd route-lens
python3 scripts/check-cases.py
bash scripts/test.sh
bash scripts/build-app.sh
open 'dist/RouteLens.app'
```

`scripts/build-app.sh` bundles `tools/` into `dist/RouteLens.app/Contents/Resources/tools/` so the packaged app runs self-contained from `/Applications/RouteLens.app`. Local builds are signed ad hoc without Apple notarization.

### Standalone CLI

Requires macOS with system Python 3.9+. Install `net-env` and `trace-domain` into `~/.local/bin`:

```sh
./tools/install.sh
```

Or run directly from the repository:

```sh
./tools/net-env
./tools/net-env --markdown --redact
./tools/trace-domain example.com cdn.example.com
./tools/trace-domain example.com cdn.example.com --markdown --mermaid --redact
./tools/trace-domain internal.example.test --no-doh
```

See [CLI tools](tools/README.md) for all flags and uninstall instructions.

## Privacy and external endpoints

RouteLens runs locally and stores no telemetry or remote logs. To perform live diagnostics, it contacts the following third-party endpoints when requested:

- **Public egress checks (`net-env` / Local Network)**: `https://myip.ipip.net/json`, `https://pubstatic.b0.upaiyun.com/?_upnode`, `https://ipinfo.io/json`, `https://ipwho.is/`, `https://api.ipify.org?format=json`, and `https://free.freeipapi.com/api/v1/json/`.
- **Domain path dissector (`trace-domain` / Domain Trace)**: queries AliDNS (`https://dns.alidns.com/resolve`) and Google DoH (`https://dns.google/resolve`) for target hostnames, and `https://ipinfo.io/<ip>/json` for public IP geolocation. When inspecting private or corporate hostnames, pass `--no-doh` to skip external DoH lookups so internal names are not sent outside your network.
- **Sharing diagnostic reports**: proxy credentials and PAC URL query/fragment tokens are masked automatically, and raw proxy process arguments are omitted. Pass `--redact` to `net-env` or `trace-domain` before pasting output into issues or documents.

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
