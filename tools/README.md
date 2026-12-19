# RouteLens CLI Tools

Zero-dependency macOS command-line utilities powered by system Python 3.9+ and built-in macOS networking tools. Both tools can run independently from the terminal or bundled inside `RouteLens.app`.

## One-Click Installation

Inject `net-env` and `trace-domain` into your local environment (`~/.local/bin` by default):

```sh
./tools/install.sh
```

Custom target directory or uninstall:

```sh
./tools/install.sh --dir /usr/local/bin
./tools/install.sh --uninstall
```

## Tools

### 1. `net-env` — Local Network, Proxy, TUN & Multi-Source Egress Analyzer

Collects and summarizes:

- Physical interface, LAN IPv4/IPv6, CIDR subnet, and default gateway
- System DNS servers and search domains
- System proxy (`scutil --proxy`), environment proxy variables, and custom `/etc/hosts` entries
- Active `utun*` virtual interfaces, owning app/proxy kernel (`mihomo`, `Clash`, `sing-box`, `Surge`, `Tailscale`, `WireGuard`, etc.), and OS route takeover policy
- Live 6-source public IPv4 egress check grouped by domestic (`IPIP.net`, `Upai`) and global (`ipinfo.io`, `ipwho.is`, `ipify`, `FreeIPAPI`) perspectives with ISP/ASN and split-routing detection

```sh
net-env                 # Colored terminal report
net-env --markdown      # Markdown summary
net-env --json          # Structured JSON output
net-env --fast          # Probe primary domestic + global sources only
net-env --no-egress     # Offline local-only check
net-env --redact        # Redact local IPs, MAC, DNS, hosts, usernames, and public egress IPs
```

### 2. `trace-domain` — End-to-End Domain Path Dissector

Inspects one or more domains or URLs concurrently across 8 dimensions:

- Real public DNS via HTTPS DoH (AliDNS & Google) bypassing local UDP/53 hijacks
- Local system DNS resolution (detects authoritative intranet split-DNS, Fake-IP, or `/etc/hosts` overrides)
- Local proxy / TUN capture and `DIRECT` vs `PROXY` inference
- Intranet / external traceroute hops
- Public egress IP, region, and ISP
- Latency metrics (`Ping`, `Connect`, `TLS`, `TTFB`) and HTTP status
- CDN fingerprinting (Cloudflare, AWS CloudFront, Alibaba Cloud, Tencent Cloud, Fastly, Akamai, Vercel, etc.), edge POP, cache status, and origin server
- TLS certificate verification (origin CA / L4 SNI passthrough vs MITM)

```sh
trace-domain example.com
trace-domain example.com api.example.com cdn.example.com
trace-domain https://cdn.example.com/assets/app.js
trace-domain example.com cdn.example.com --markdown --mermaid
trace-domain example.com --json
trace-domain internal.example.test --no-doh     # Skip external AliDNS/Google DoH queries
trace-domain example.com --markdown --redact    # Redact local/public IPs before sharing
```

## Privacy notes

- `net-env` queries 6 public IP endpoints (unless `--no-egress` is set). Proxy passwords and PAC URL query/fragment parameters are masked automatically.
- `trace-domain` sends target hostnames to AliDNS (`dns.alidns.com`) and Google DoH (`dns.google`) unless `--no-doh` is passed, and queries `ipinfo.io` for public IP geolocation.
- Use `--redact` when pasting diagnostic output into bug reports, issues, or shared docs.
