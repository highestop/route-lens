# Build and Testing Guide

```sh
python3 scripts/check-cases.py
bash scripts/test.sh
bash scripts/build-app.sh
open 'dist/RouteLens.app'
```

Requires Swift 6, the macOS SDK (deployment target macOS 14), and a graphical macOS session for native view layout checks. There are no third-party Swift dependencies. The Release bundle identifier is `com.highestop.RouteLens` at `dist/RouteLens.app`; local builds are ad-hoc signed without notarization.

Canonical GWT cases and synthetic fixtures live in [Tests/Fixtures/cases.json](../../../Tests/Fixtures/cases.json). Each automated case maps to a named Swift Testing entry containing its `caseId`.

| Case | Entry | Level |
| --- | --- | --- |
| EXIT-001 | `decodeExit` | Unit: six response schemas and client-vs-CDN identity |
| EXIT-002 | `rejectExit` | Unit: malformed, API-error, and IPv6-only responses |
| EXIT-003 | `measureSources` | Integration: source pipeline with controlled replies and exact request URLs |
| EXIT-004 | `metadataFailure` | Integration: optional lookup and HTTP failures without cross-source fallback |
| LAN-001 | `localAddresses` | Unit: active address filtering |
| LAN-002 | `representativeAddresses` | Unit: representative IPv4/IPv6 selection and scoped IPv6 display |
| PROXY-001 | `configuredProxies` | Unit: scoped system proxy settings and PAC privacy |
| PROXY-002 | `requestProxyEvidence` | Integration: echo-specific proxy observation metrics |
| PROXY-003 | `recognizeProxyCores` | Unit: proxy core recognition |
| PROXY-004 | `proxyStatusSemantics` | Unit: independent proxy/TUN status labels |
| PROXY-005 | `tunRouteStatus` | Unit: route-query TUN classification |
| RUN-001 | `launchAndRefresh` | Integration: launch, reopen, and overlap suppression |
| RUN-002 | `failedRefresh` | Integration: per-source stale result preservation and recovery |
| RUN-003 | `partialSources` | Integration: independent publication and partial availability |
| RUN-004 | `localEnvAndSplitExitSummary` | Integration: `LocalEnvReport` decoding and split-vs-unified exit summary |
| RUN-005 | `domainTraceIndependentFlow` | Integration: domain target parsing and independent Domain Trace flow |
| UI-002 | `panelHasVisibleContent` | Native layout integration: opaque Light/Dark surfaces, content-fitting heights, and header controls |
| UI-001 | Manual acceptance | Release app alignment, URL browser navigation, scoped-address tooltips, shortcuts |
| READONLY-001 | Manual acceptance | Runtime side-effect audit against unchanged OS network configuration |
| ICON-001 | Manual acceptance | Release bundle icon and menu bar template inspection |
| INSTALL-001 | Manual acceptance | `/Applications/RouteLens.app` installation and launch |
| UI-003 | Manual acceptance | Popover Light/Dark opaque background, border, and arrow appearance |
| UI-004 | Manual acceptance | Menu bar toggle, dismissal, focus, and Reduce Motion behavior |
| UI-005 | Manual acceptance | Header Refresh/Quit controls, disabled states, and keyboard shortcuts |

Keep local build artifacts, acceptance logs, and any live network outputs under ignored directories (`dist/`, `work/`). Never commit live network addresses or personal environment reports to the repository.
