# RouteLens Product Specification

RouteLens is a native macOS 14+ menu bar app (`RouteLens.app`, bundle identifier `com.highestop.RouteLens`) and standalone CLI toolkit (`tools/net-env` and `tools/trace-domain`).

## Features

| Feature | User-visible contract |
| --- | --- |
| LAN | Reads active physical and bridge interfaces. Prefers physical interfaces before bridges; for IPv6 prefers global, then ULA, then link-local. Retains link-local scope IDs internally and in help text while displaying the unscoped address. |
| EXIT | Queries six independent public IPv4 sources grouped into domestic (`IPIP.net`, `Upai`) and global (`ipwho.is`, `ipinfo.io`, `ipify IPv4`, `FreeIPAPI`) perspectives. Preserves each source's own result and ISP/region metadata without cross-source substitution. Rejects IPv6-only replies for IPv4 rows and dates stale results on refresh failure. |
| PROXY | Inspects active `utun*` virtual interfaces, owning apps/kernels, route takeover policy, configured system/environment proxies, DNS resolvers, and custom `/etc/hosts` entries without exposing PAC URLs or credentials. |
| TRACE | Dissects one or more domains or URLs across eight dimensions (public vs local DNS, proxy/TUN capture, route hops, egress IP/region/ISP, latency, CDN/origin, TLS issuer/MITM check) and exports Markdown tables and Mermaid flowcharts. |
| UI | Native `NSStatusItem` + `NSPopover` with opaque Light and Dark window backgrounds (arrow included), content-fitting height capped by the visible screen, native segmented tabs and `NSSearchField`, 28-point circular Liquid Glass header Refresh (`⌘R`) and Quit (`⌘Q`) controls, standard bordered content-layer buttons, and an opaque system toast for copy feedback. |
| RUN | Runs one refresh on launch, does not auto-refresh on popover reopen, suppresses overlapping refreshes, and runs Domain Trace independently of Local Network refresh. |

## Public IPv4 Sources

| Source | Group | Primary HTTPS GET |
| --- | --- | --- |
| IPIP.net | Domestic | https://myip.ipip.net/json |
| Upai | Domestic | https://pubstatic.b0.upaiyun.com/?_upnode |
| ipwho.is | Global | https://ipwho.is/ |
| ipinfo.io | Global | https://ipinfo.io/json |
| ipify IPv4 | Global | https://api.ipify.org?format=json |
| FreeIPAPI | Global | https://free.freeipapi.com/api/v1/json/ |

Upai's `remote_addr` and `remote_addr_location` identify the client exit rather than the CDN node (`addr`/`addr_location`). IPIP's location list separates ISP metadata from geographic region. `ipify` has no geolocation field and optionally queries `https://ipwho.is/<observed-IPv4>`, requiring an exact IP match; metadata failure retains the echoed IP. Requests follow system routing/proxy/PAC rules with normal TLS validation and no URL cache, cookie, or credential persistence.

## Privacy and Read-Only Guarantee

All local network diagnostics stay on the Mac. Runtime code never modifies routes, DNS, proxies, VPN settings, `/etc/hosts`, or persistent state files. Clipboard writes and browser link navigation occur only on explicit user action.

## Verification

Canonical Given-When-Then cases and synthetic fixtures live in [Tests/Fixtures/cases.json](../../Tests/Fixtures/cases.json). See the [testing guide](../engineering/testing/guide.md) for automated and manual checks.
