# Architecture

- **Shell & UI**: Native AppKit `NSStatusItem` + transient `NSPopover` hosting SwiftUI views (`macOS 14+`, zero third-party Swift dependencies). The popover paints an opaque window background matching the current Light/Dark appearance (including the attachment arrow) and fits height to content up to the visible screen height. Motion honors Reduce Motion.
- **Local Network & Egress**: `NetworkSnapshot` reads local interfaces with `getifaddrs`; `ToolRunner` executes the bundled read-only Python tools (`tools/net-env`, `tools/trace-domain`) and decodes structured JSON into `LocalEnvReport` and `DomainTraceReport`.
- **Six-Source Public IPv4 Pipeline**: `PublicIPSource` defines the canonical source list, URLs, and display grouping. `PublicIPService` parses each response schema independently and validates IPv4. `ipify` optionally enriches geolocation via `ipwho.is/<IP>` with strict IP equality validation.
- **State Management**: `AppModel` runs concurrent source tasks in a structured task group, publishes completions independently, suppresses overlapping refreshes, and keeps Domain Trace state decoupled from Local Network refreshes.
- **Networking & Privacy**: Every HTTP probe uses an ephemeral `URLSession` with normal TLS/ATS validation, system proxy/PAC routing, and caching/cookie/credential storage disabled.
- **Icons**: A single canonical Lucide Radar SVG generates the application ICNS (`RouteLens.icns`) and 18/36 px monochrome menu bar template assets (`RouteLensStatusTemplate`).

## References

- [IPwho.is](https://ipwhois.io/documentation)
- [IPinfo JSON](https://ipinfo.io/json)
- [FreeIPAPI](https://freeipapi.com/docs/api-reference/get-ip-info)
- [IPIP.net](https://myip.ipip.net/json)
- [ipify](https://www.ipify.org/)
- [Apple Human Interface Guidelines — Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- [NSPopover](https://developer.apple.com/documentation/appkit/nspopover)
