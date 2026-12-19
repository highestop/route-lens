#!/usr/bin/env python3
"""Shared network inspection helpers for ip-info / net-tools (Python 3.9+, stdlib only)."""

from __future__ import annotations

import concurrent.futures
import ipaddress
import json
import os
import re
import subprocess
import unicodedata
import urllib.parse
from typing import Any, Dict, List, Optional, Tuple


# ---------------------------------------------------------------------------
# Terminal styling & CJK-aware formatting
# ---------------------------------------------------------------------------

class Style:
    def __init__(self, enabled: bool = True) -> None:
        self.enabled = enabled

    def _wrap(self, code: str, text: str) -> str:
        if not self.enabled:
            return text
        return f"\033[{code}m{text}\033[0m"

    def bold(self, text: str) -> str:
        return self._wrap("1", text)

    def dim(self, text: str) -> str:
        return self._wrap("2", text)

    def cyan(self, text: str) -> str:
        return self._wrap("36", text)

    def green(self, text: str) -> str:
        return self._wrap("32", text)

    def yellow(self, text: str) -> str:
        return self._wrap("33", text)

    def red(self, text: str) -> str:
        return self._wrap("31", text)

    def magenta(self, text: str) -> str:
        return self._wrap("35", text)

    def blue(self, text: str) -> str:
        return self._wrap("34", text)


ANSI_RE = re.compile(r"\x1b\[[0-9;]*m")


def strip_ansi(text: str) -> str:
    return ANSI_RE.sub("", text)


def display_width(text: str) -> int:
    clean = strip_ansi(text)
    w = 0
    for ch in clean:
        eaw = unicodedata.east_asian_width(ch)
        w += 2 if eaw in ("W", "F") else 1
    return w


def pad_right(text: str, width: int) -> str:
    diff = width - display_width(text)
    return text + (" " * max(0, diff))


def render_table(headers: List[str], rows: List[List[str]]) -> str:
    widths = [display_width(h) for h in headers]
    for row in rows:
        for i, cell in enumerate(row):
            if i < len(widths):
                widths[i] = max(widths[i], display_width(cell))

    def fmt_row(cols: List[str]) -> str:
        padded = [pad_right(cols[i] if i < len(cols) else "", widths[i]) for i in range(len(widths))]
        return "| " + " | ".join(padded) + " |"

    sep = "|-" + "-|-".join("-" * w for w in widths) + "-|"
    lines = [fmt_row(headers), sep]
    for row in rows:
        lines.append(fmt_row(row))
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# Subprocess & HTTP helpers
# ---------------------------------------------------------------------------

def run_cmd(args: List[str], timeout: float = 8.0, stdin_text: Optional[str] = None) -> Tuple[int, str, str]:
    try:
        proc = subprocess.run(
            args,
            input=stdin_text,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return proc.returncode, proc.stdout, proc.stderr
    except subprocess.TimeoutExpired as exc:
        out = exc.stdout if isinstance(exc.stdout, str) else (exc.stdout.decode("utf-8", "ignore") if exc.stdout else "")
        err = exc.stderr if isinstance(exc.stderr, str) else (exc.stderr.decode("utf-8", "ignore") if exc.stderr else "")
        return 124, out, err or f"timeout after {timeout}s"
    except FileNotFoundError:
        return 127, "", f"command not found: {args[0]}"
    except Exception as exc:
        return 1, "", str(exc)


def http_get_text(url: str, timeout: float = 6.0, no_proxy: bool = False) -> Tuple[Optional[str], Optional[str]]:
    cmd = [
        "curl",
        "-sS",
        "--proto",
        "=http,https",
        "--proto-redir",
        "=http,https",
        "--max-time",
        str(timeout),
        "-H",
        "Accept: application/json",
        "-H",
        "User-Agent: RouteLens/0.4 (macOS)",
    ]
    if no_proxy:
        cmd.extend(["--noproxy", "*"])
    cmd.extend(["--", url])
    rc, out, err = run_cmd(cmd, timeout=timeout + 2)
    if rc != 0:
        return None, err.strip() or f"curl exit {rc}"
    return out.strip(), None


# ---------------------------------------------------------------------------
# Knowledge dictionaries (6 Public IP Sources / ASN / POP / Proxy Kernels / CAs)
# ---------------------------------------------------------------------------

PUBLIC_IP_SOURCES: List[Dict[str, str]] = [
    {"id": "ipip", "name": "IPIP.net", "group": "domestic", "url": "https://myip.ipip.net/json"},
    {"id": "upai", "name": "Upai", "group": "domestic", "url": "https://pubstatic.b0.upaiyun.com/?_upnode"},
    {"id": "ipinfo", "name": "ipinfo.io", "group": "global", "url": "https://ipinfo.io/json"},
    {"id": "ipwhois", "name": "ipwho.is", "group": "global", "url": "https://ipwho.is/"},
    {"id": "ipify", "name": "ipify IPv4", "group": "global", "url": "https://api.ipify.org?format=json"},
    {"id": "freeipapi", "name": "FreeIPAPI", "group": "global", "url": "https://free.freeipapi.com/api/v1/json/"},
]

ASN_LABELS: Dict[str, str] = {
    "AS37963": "阿里云/中国大陆",
    "AS45102": "阿里云/海外",
    "AS45090": "腾讯云/中国大陆",
    "AS132203": "腾讯云/海外",
    "AS4134": "中国电信 163",
    "AS4809": "中国电信 CN2",
    "AS4808": "中国联通/北京",
    "AS4837": "中国联通 169",
    "AS9929": "中国联通 9929",
    "AS9808": "中国移动",
    "AS56040": "中国移动/广东",
    "AS56048": "中国移动/北京",
    "AS58453": "中国移动国际 CMI",
    "AS13335": "Cloudflare",
    "AS16509": "Amazon AWS",
    "AS14618": "Amazon AWS",
    "AS15169": "Google",
    "AS8075": "Microsoft Azure",
    "AS20940": "Akamai",
    "AS54113": "Fastly",
    "AS32934": "Meta",
    "AS134774": "华为云",
    "AS55990": "华为云",
    "AS137718": "火山引擎",
    "AS396982": "Google Cloud",
    "AS25820": "IT7 Networks",
    "AS14061": "DigitalOcean",
    "AS63949": "Akamai/Linode",
    "AS20473": "Vultr",
}

POP_CITY_MAP: Dict[str, str] = {
    "HKG": "香港",
    "SIN": "新加坡",
    "NRT": "东京",
    "HND": "东京",
    "KIX": "大阪",
    "TPE": "台北",
    "ICN": "首尔",
    "KUL": "吉隆坡",
    "BKK": "曼谷",
    "MNL": "马尼拉",
    "SGN": "胡志明市",
    "SYD": "悉尼",
    "MEL": "墨尔本",
    "LAX": "洛杉矶",
    "SJC": "圣何塞",
    "SFO": "旧金山",
    "SEA": "西雅图",
    "IAD": "美东/弗吉尼亚",
    "EWR": "纽约/纽瓦克",
    "JFK": "纽约",
    "ORD": "芝加哥",
    "DFW": "达拉斯",
    "ATL": "亚特兰大",
    "MIA": "迈阿密",
    "YVR": "温哥华",
    "YYZ": "多伦多",
    "LHR": "伦敦",
    "FRA": "法兰克福",
    "AMS": "阿姆斯特丹",
    "CDG": "巴黎",
    "MAD": "马德里",
    "MXP": "米兰",
    "ZRH": "苏黎世",
    "ARN": "斯德哥尔摩",
    "BOM": "孟买",
    "DEL": "新德里",
    "DXB": "迪拜",
    "SHA": "上海",
    "PVG": "上海",
    "PEK": "北京",
    "BJS": "北京",
    "SZX": "深圳",
    "CAN": "广州",
    "HGH": "杭州",
    "CTU": "成都",
}

PUBLIC_CA_KEYWORDS = [
    "digicert",
    "google trust services",
    "let's encrypt",
    "letsencrypt",
    "globalsign",
    "sectigo",
    "amazon",
    "cloudflare",
    "entrust",
    "zerossl",
    "geotrust",
    "godaddy",
    "thawte",
    "comodo",
    "buypass",
    "ssl.com",
    "trustasia",
    "cfca",
    "actalis",
    "usertrust",
    "isrg",
]

TUN_KERNEL_PATTERNS: List[Tuple[str, str, str]] = [
    (r"\bmihomo\b", "mihomo (Clash Meta)", "proxy_tun"),
    (r"\bclash[-_.]?(meta|premium|verge)?\b", "Clash", "proxy_tun"),
    (r"\bsing-box\b", "sing-box", "proxy_tun"),
    (r"\bsurge\b", "Surge", "proxy_tun"),
    (r"\bflclash\b", "FlClash", "proxy_tun"),
    (r"\bxray\b", "Xray", "proxy_tun"),
    (r"\bv2ray\b", "V2Ray", "proxy_tun"),
    (r"\btailscaled\b", "Tailscale", "vpn_tun"),
    (r"\bwireguard-go\b|\bwireguard\b", "WireGuard", "vpn_tun"),
    (r"\bopenvpn\b", "OpenVPN", "vpn_tun"),
    (r"\bwarp-svc\b|\bcloudflare.*warp\b", "Cloudflare WARP", "vpn_tun"),
    (r"\bopenconnect\b|\bvpnagentd\b|\banyconnect\b", "Cisco AnyConnect / OpenConnect", "vpn_tun"),
    (r"\beasyconnect\b|\bsangfor\b", "Sangfor EasyConnect", "vpn_tun"),
    (r"\bcorplink\b|\bfeilian\b", "CorpLink (飞连)", "corp_security"),
    (r"\bzscaler\b", "Zscaler", "corp_security"),
    (r"\bproxifier\b", "Proxifier", "proxy_app"),
    (r"\bwhistle\b", "Whistle", "proxy_app"),
    (r"\bcharles\b", "Charles", "proxy_app"),
]


# ---------------------------------------------------------------------------
# IP classification & geolocation
# ---------------------------------------------------------------------------

def normalize_ip_address(ip_str: str, allow_zone: bool = True) -> Optional[str]:
    """Validate and return a canonical IP string without any zone suffix."""
    raw = (ip_str or "").strip()
    if not raw or any(ch.isspace() for ch in raw):
        return None
    if "%" in raw:
        if not allow_zone:
            return None
        addr_part, zone = raw.split("%", 1)
        if not zone or not re.fullmatch(r"[A-Za-z0-9._-]+", zone):
            return None
    else:
        addr_part = raw
    try:
        ip = ipaddress.ip_address(addr_part)
    except ValueError:
        return None
    if "%" in raw and not isinstance(ip, ipaddress.IPv6Address):
        return None
    return str(ip)


def is_safe_hostname(host: str) -> bool:
    """Reject leading dashes, whitespace, and control characters before passing host to subprocesses."""
    if not host or len(host) > 255 or host.startswith("-"):
        return False
    if any(ord(ch) <= 32 or ord(ch) == 127 for ch in host):
        return False
    # Allow IPv4, IPv6, and standard DNS hostnames (including punycode/underscores).
    if normalize_ip_address(host, allow_zone=False) is not None:
        return True
    return re.fullmatch(r"[A-Za-z0-9._-]+", host) is not None


def classify_ip(ip_str: str) -> Dict[str, Any]:
    clean = normalize_ip_address(ip_str, allow_zone=True)
    if clean is None:
        return {"type": "invalid", "label": "无效 IP", "is_private": False, "is_fake_ip": False}
    ip = ipaddress.ip_address(clean)

    if ip.is_loopback:
        return {"type": "loopback", "label": "本机回环 (Loopback)", "is_private": True, "is_fake_ip": False}
    if isinstance(ip, ipaddress.IPv4Address) and ip in ipaddress.ip_network("198.18.0.0/15"):
        return {"type": "fake_ip", "label": "代理 Fake-IP (198.18.0.0/15)", "is_private": True, "is_fake_ip": True}
    if isinstance(ip, ipaddress.IPv4Address) and ip in ipaddress.ip_network("100.64.0.0/10"):
        return {"type": "cgnat", "label": "CGNAT / 内网隧道 (100.64.0.0/10)", "is_private": True, "is_fake_ip": False}
    if ip.is_link_local:
        return {"type": "link_local", "label": "链路本地地址", "is_private": True, "is_fake_ip": False}
    if ip.is_private:
        return {"type": "private", "label": "内网私网 IP (RFC1918)", "is_private": True, "is_fake_ip": False}
    return {"type": "public", "label": "公网 IP", "is_private": False, "is_fake_ip": False}


def dedup_words(text: str) -> str:
    tokens = text.split()
    out: List[str] = []
    for t in tokens:
        if not out or out[-1] != t:
            out.append(t)
    return " ".join(out)


def dedup_list(parts: List[str]) -> List[str]:
    out: List[str] = []
    for p in parts:
        s = (p or "").strip()
        if s and s not in out:
            out.append(s)
    return out


def format_isp(asn: str, asn_cn: str, org: str) -> str:
    if asn_cn and asn_cn.lower() not in org.lower():
        return f"{asn_cn} ({asn})" if asn else asn_cn
    return org or asn_cn


_IP_GEO_CACHE: Dict[str, Dict[str, Any]] = {}


def lookup_ip_geo(ip_str: str, timeout: float = 5.0) -> Dict[str, Any]:
    clean_ip = normalize_ip_address(ip_str, allow_zone=False)
    if clean_ip is None:
        cls = classify_ip(ip_str)
        return {"ip": ip_str, "type": cls["type"], "label": cls["label"], "summary": cls["label"]}

    if clean_ip in _IP_GEO_CACHE:
        return _IP_GEO_CACHE[clean_ip]

    cls = classify_ip(clean_ip)
    if cls["type"] != "public":
        res = {"ip": clean_ip, "type": cls["type"], "label": cls["label"], "summary": cls["label"]}
        _IP_GEO_CACHE[clean_ip] = res
        return res

    raw, err = http_get_text(f"https://ipinfo.io/{urllib.parse.quote(clean_ip, safe='')}/json", timeout=timeout)
    if raw:
        try:
            data = json.loads(raw)
            org = data.get("org", "")
            asn = org.split()[0] if org.startswith("AS") else ""
            asn_cn = ASN_LABELS.get(asn, "")
            loc_parts = dedup_list([data.get("country", ""), data.get("region", ""), data.get("city", "")])
            loc_str = " ".join(loc_parts)
            isp_str = format_isp(asn, asn_cn, org)
            summary = " / ".join(p for p in [loc_str, isp_str] if p) or "公网 IP"
            res = {
                "ip": clean_ip,
                "type": "public",
                "country": data.get("country", ""),
                "region": data.get("region", ""),
                "city": data.get("city", ""),
                "org": org,
                "asn": asn,
                "asn_cn": asn_cn,
                "summary": summary,
            }
            _IP_GEO_CACHE[clean_ip] = res
            return res
        except Exception:
            pass

    res = {"ip": clean_ip, "type": "public", "summary": f"公网 IP (归属查询失败: {err or 'unknown'})"}
    _IP_GEO_CACHE[clean_ip] = res
    return res


def _probe_single_public_source(spec: Dict[str, str], timeout: float = 6.0) -> Dict[str, Any]:
    sid = spec["id"]
    url = spec["url"]
    base = {
        "id": sid,
        "name": spec["name"],
        "group": spec["group"],
        "url": url,
        "ok": False,
        "ip": "",
        "location": "",
        "isp": "",
        "country_code": "",
        "error": "",
    }
    raw, err = http_get_text(url, timeout=timeout)
    if not raw:
        base["error"] = err or "request failed"
        return base

    try:
        root = json.loads(raw)
        if not isinstance(root, dict) or root.get("success") is False:
            base["error"] = "invalid response"
            return base
    except Exception:
        base["error"] = "invalid JSON"
        return base

    ip_val = ""
    loc_parts: List[str] = []
    isp_val = ""
    cc = ""

    if sid == "ipip":
        if root.get("ret") != "ok" or not isinstance(root.get("data"), dict):
            base["error"] = "invalid response"
            return base
        body = root["data"]
        ip_val = str(body.get("ip", "")).strip()
        raw_loc = body.get("location") or []
        if isinstance(raw_loc, list):
            loc_parts = [str(x).strip() for x in raw_loc[:4] if str(x).strip()]
            if len(raw_loc) >= 5 and str(raw_loc[4]).strip():
                isp_val = str(raw_loc[4]).strip()
    elif sid == "upai":
        ip_val = str(root.get("remote_addr", "")).strip()
        loc_obj = root.get("remote_addr_location") or {}
        if isinstance(loc_obj, dict):
            loc_parts = [str(loc_obj.get(k, "")).strip() for k in ("country", "province", "city")]
            isp_val = str(loc_obj.get("isp", "")).strip()
    elif sid == "ipinfo":
        ip_val = str(root.get("ip", "")).strip()
        cc = str(root.get("country", "")).strip()
        loc_parts = [cc, str(root.get("region", "")).strip(), str(root.get("city", "")).strip()]
        org = str(root.get("org", "")).strip()
        asn = org.split()[0] if org.startswith("AS") else ""
        isp_val = format_isp(asn, ASN_LABELS.get(asn, ""), org)
    elif sid == "ipwhois":
        ip_val = str(root.get("ip", "")).strip()
        cc = str(root.get("country_code", "")).strip()
        loc_parts = [str(root.get("country", "")).strip(), str(root.get("region", "")).strip(), str(root.get("city", "")).strip()]
        conn = root.get("connection") or {}
        if isinstance(conn, dict):
            asn_num = conn.get("asn")
            asn = f"AS{asn_num}" if asn_num else ""
            org = str(conn.get("isp") or conn.get("org") or "").strip()
            isp_val = format_isp(asn, ASN_LABELS.get(asn, ""), f"{asn} {org}".strip() if asn else org)
    elif sid == "freeipapi":
        ver = root.get("ipVersion")
        if ver is not None and ver != 4:
            base["error"] = "IPv6 response" if ver == 6 else "invalid response"
            return base
        ip_val = str(root.get("ipAddress", "")).strip()
        cc = str(root.get("countryCode", "")).strip()
        loc_parts = [str(root.get("countryName", "")).strip(), str(root.get("regionName", "")).strip(), str(root.get("cityName", "")).strip()]
    elif sid == "ipify":
        ip_val = str(root.get("ip", "")).strip()
        if ip_val:
            # Optional ipwho.is lookup bound to exact echoed IPv4
            meta_raw, _ = http_get_text(f"https://ipwho.is/{urllib.parse.quote(ip_val)}", timeout=timeout)
            if meta_raw:
                try:
                    m = json.loads(meta_raw)
                    if isinstance(m, dict) and m.get("success") is not False and str(m.get("ip", "")).strip() == ip_val:
                        cc = str(m.get("country_code", "")).strip()
                        loc_parts = [str(m.get("country", "")).strip(), str(m.get("region", "")).strip(), str(m.get("city", "")).strip()]
                        conn = m.get("connection") or {}
                        if isinstance(conn, dict):
                            asn_num = conn.get("asn")
                            asn = f"AS{asn_num}" if asn_num else ""
                            org = str(conn.get("isp") or conn.get("org") or "").strip()
                            isp_val = format_isp(asn, ASN_LABELS.get(asn, ""), f"{asn} {org}".strip() if asn else org)
                except Exception:
                    pass

    # Validate IPv4
    try:
        parsed_ip = ipaddress.ip_address(ip_val)
        if not isinstance(parsed_ip, ipaddress.IPv4Address):
            base["error"] = "IPv6 response"
            return base
    except ValueError:
        base["error"] = "invalid IP"
        return base

    loc_str = " · ".join(dedup_list(loc_parts))
    base.update(
        {
            "ok": True,
            "ip": ip_val,
            "location": loc_str,
            "isp": isp_val,
            "country_code": cc,
            "summary": " ".join(p for p in [loc_str, isp_val] if p).strip(),
        }
    )
    return base


def probe_egress_ips(timeout: float = 6.0, fast: bool = False) -> Dict[str, Any]:
    """Concurrently probe all 6 IP sources (or fast 2 primary sources: ipip + ipinfo)."""
    selected = (
        [s for s in PUBLIC_IP_SOURCES if s["id"] in ("ipip", "ipinfo")]
        if fast
        else list(PUBLIC_IP_SOURCES)
    )
    results_map: Dict[str, Dict[str, Any]] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(selected)) as pool:
        futs = {pool.submit(_probe_single_public_source, spec, timeout): spec["id"] for spec in selected}
        for fut in concurrent.futures.as_completed(futs):
            sid = futs[fut]
            results_map[sid] = fut.result()

    ordered_sources = [results_map[s["id"]] for s in selected]
    dom_ok = [r for r in ordered_sources if r["group"] == "domestic" and r["ok"]]
    glb_ok = [r for r in ordered_sources if r["group"] == "global" and r["ok"]]

    dom_ips = dedup_list([r["ip"] for r in dom_ok])
    glb_ips = dedup_list([r["ip"] for r in glb_ok])

    def summarize_primary(items: List[Dict[str, Any]], fallback_err: str) -> Dict[str, Any]:
        if not items:
            return {"ok": False, "error": fallback_err}
        first = items[0]
        loc_with_isp = " ".join(p for p in [first.get("location", ""), first.get("isp", "")] if p).strip()
        return {
            "ok": True,
            "source": first["name"],
            "ip": first["ip"],
            "location": loc_with_isp or first.get("location", ""),
            "isp": first.get("isp", ""),
            "country_code": first.get("country_code", ""),
        }

    dom_err = "; ".join(f"{r['name']}: {r['error']}" for r in ordered_sources if r["group"] == "domestic" and not r["ok"]) or "probe failed"
    glb_err = "; ".join(f"{r['name']}: {r['error']}" for r in ordered_sources if r["group"] == "global" and not r["ok"]) or "probe failed"

    domestic = summarize_primary(dom_ok, dom_err)
    global_exit = summarize_primary(glb_ok, glb_err)

    is_split = bool(domestic.get("ok") and global_exit.get("ok") and domestic.get("ip") != global_exit.get("ip"))
    has_divergence = len(dom_ips) > 1 or len(glb_ips) > 1

    return {
        "domestic": domestic,
        "global": global_exit,
        "domestic_ips": dom_ips,
        "global_ips": glb_ips,
        "is_split_egress": is_split,
        "has_intra_group_divergence": has_divergence,
        "sources": ordered_sources,
    }


# ---------------------------------------------------------------------------
# Local macOS network & proxy environment inspection
# ---------------------------------------------------------------------------

def hex_netmask_to_prefix(hex_mask: str) -> Optional[int]:
    try:
        val = int(hex_mask, 16)
        return bin(val).count("1")
    except ValueError:
        return None


def parse_default_route() -> Dict[str, Any]:
    rc, out, _ = run_cmd(["route", "-n", "get", "default"])
    res: Dict[str, Any] = {"gateway": "", "interface": ""}
    if rc == 0:
        for line in out.splitlines():
            m = re.match(r"^\s*gateway:\s*(\S+)", line)
            if m:
                res["gateway"] = m.group(1)
            m = re.match(r"^\s*interface:\s*(\S+)", line)
            if m:
                res["interface"] = m.group(1)
    return res


def parse_interfaces() -> List[Dict[str, Any]]:
    rc, out, _ = run_cmd(["ifconfig"])
    if rc != 0:
        return []
    ifaces: List[Dict[str, Any]] = []
    current: Optional[Dict[str, Any]] = None
    for line in out.splitlines():
        m_hdr = re.match(r"^([a-zA-Z0-9]+):\s+flags=([0-9a-fA-Fx]+)<([^>]*)>", line)
        if m_hdr:
            if current:
                ifaces.append(current)
            current = {
                "name": m_hdr.group(1),
                "flags": m_hdr.group(3).split(","),
                "ipv4": [],
                "ipv6": [],
                "status": "",
                "mac": "",
            }
            continue
        if not current:
            continue
        m_inet = re.match(r"^\s+inet\s+(\d+\.\d+\.\d+\.\d+)\s+(?:-->\s+(\d+\.\d+\.\d+\.\d+)\s+)?netmask\s+(0x[0-9a-fA-F]+)", line)
        if m_inet:
            ip_val = m_inet.group(1)
            peer = m_inet.group(2) or ""
            prefix = hex_netmask_to_prefix(m_inet.group(3))
            current["ipv4"].append({"ip": ip_val, "peer": peer, "prefix": prefix})
        m_inet6 = re.match(r"^\s+inet6\s+([0-9a-fA-F:]+(?:%[a-zA-Z0-9]+)?)\s+prefixlen\s+(\d+)", line)
        if m_inet6:
            ip6 = m_inet6.group(1)
            if not ip6.lower().startswith(("ff", "::1")):
                current["ipv6"].append({"ip": ip6, "display": ip6.split("%", 1)[0], "prefix": int(m_inet6.group(2))})
        m_status = re.match(r"^\s+status:\s+(.+)", line)
        if m_status:
            current["status"] = m_status.group(1).strip()
        m_ether = re.match(r"^\s+ether\s+([0-9a-fA-F:]+)", line)
        if m_ether:
            current["mac"] = m_ether.group(1).strip()
    if current:
        ifaces.append(current)
    return ifaces


def parse_dns_config() -> Dict[str, Any]:
    rc, out, _ = run_cmd(["scutil", "--dns"])
    if rc != 0:
        return {"primary": {}, "resolvers": []}

    resolvers: List[Dict[str, Any]] = []
    cur: Optional[Dict[str, Any]] = None
    in_scoped = False

    for line in out.splitlines():
        if "DNS configuration (for scoped queries)" in line:
            in_scoped = True
            if cur:
                resolvers.append(cur)
                cur = None
            continue
        if in_scoped:
            continue

        m_res = re.match(r"^resolver #(\d+)", line.strip())
        if m_res:
            if cur:
                resolvers.append(cur)
            cur = {
                "id": int(m_res.group(1)),
                "nameservers": [],
                "search_domains": [],
                "domain": "",
                "options": "",
                "if_index": "",
            }
            continue
        if not cur:
            continue

        m_ns = re.match(r"^\s*nameserver\[\d+\]\s*:\s*(\S+)", line)
        if m_ns:
            cur["nameservers"].append(m_ns.group(1))
        m_sd = re.match(r"^\s*search domain\[\d+\]\s*:\s*(\S+)", line)
        if m_sd:
            cur["search_domains"].append(m_sd.group(1))
        m_dom = re.match(r"^\s*domain\s*:\s*(\S+)", line)
        if m_dom:
            cur["domain"] = m_dom.group(1)
        m_opt = re.match(r"^\s*options\s*:\s*(.+)", line)
        if m_opt:
            cur["options"] = m_opt.group(1).strip()
        m_if = re.match(r"^\s*if_index\s*:\s*(.+)", line)
        if m_if:
            cur["if_index"] = m_if.group(1).strip()

    if cur:
        resolvers.append(cur)

    active_resolvers = [r for r in resolvers if r["nameservers"]]
    primary = active_resolvers[0] if active_resolvers else {}
    return {"primary": primary, "resolvers": active_resolvers}


def mask_proxy_url(val: str) -> str:
    """Mask userinfo passwords and redact query/fragment tokens in proxy or PAC URLs."""
    text = (val or "").strip()
    if not text:
        return ""
    masked = re.sub(r"(://[^:/\s]+:)[^@\s]+(@)", r"\1***\2", text)
    parsed = urllib.parse.urlsplit(masked)
    if parsed.scheme and parsed.netloc:
        netloc = parsed.netloc
        if "@" in netloc:
            userinfo, hostport = netloc.rsplit("@", 1)
            if ":" in userinfo:
                user = userinfo.split(":", 1)[0]
                netloc = f"{user}:***@{hostport}"
            else:
                netloc = f"***@{hostport}"
        query = "***" if parsed.query else ""
        fragment = "***" if parsed.fragment else ""
        return urllib.parse.urlunsplit((parsed.scheme, netloc, parsed.path, query, fragment))
    # Fallback for schemeless strings containing query/fragment parameters
    masked = re.sub(r"(\?)[^#\s]+", r"\1***", masked)
    masked = re.sub(r"(#)\S+", r"\1***", masked)
    return masked


def parse_system_proxy() -> Dict[str, Any]:
    rc, out, _ = run_cmd(["scutil", "--proxy"])
    info: Dict[str, Any] = {
        "http_enabled": False,
        "http": "",
        "https_enabled": False,
        "https": "",
        "socks_enabled": False,
        "socks": "",
        "pac_enabled": False,
        "pac_url": "",
        "exceptions": [],
        "env_proxies": {},
    }
    if rc == 0:
        kv: Dict[str, str] = {}
        in_exc = False
        for line in out.splitlines():
            s = line.strip()
            if s.startswith("ExceptionsList"):
                in_exc = True
                continue
            if in_exc:
                if s == "}":
                    in_exc = False
                    continue
                m_e = re.match(r"^\d+\s*:\s*(.+)", s)
                if m_e:
                    info["exceptions"].append(m_e.group(1).strip())
                continue
            m = re.match(r"^(\w+)\s*:\s*(.+)$", s)
            if m:
                kv[m.group(1)] = m.group(2).strip()

        info["http_enabled"] = kv.get("HTTPEnable") == "1"
        if info["http_enabled"]:
            info["http"] = f"{kv.get('HTTPProxy', '')}:{kv.get('HTTPPort', '')}"
        info["https_enabled"] = kv.get("HTTPSEnable") == "1"
        if info["https_enabled"]:
            info["https"] = f"{kv.get('HTTPSProxy', '')}:{kv.get('HTTPSPort', '')}"
        info["socks_enabled"] = kv.get("SOCKSEnable") == "1"
        if info["socks_enabled"]:
            info["socks"] = f"{kv.get('SOCKSProxy', '')}:{kv.get('SOCKSPort', '')}"
        info["pac_enabled"] = kv.get("ProxyAutoConfigEnable") == "1"
        if info["pac_enabled"]:
            info["pac_url"] = mask_proxy_url(kv.get("ProxyAutoConfigURLString", ""))

    for k, v in os.environ.items():
        if k.lower() in ("http_proxy", "https_proxy", "all_proxy", "no_proxy") and v:
            info["env_proxies"][k] = mask_proxy_url(v)

    return info


def parse_etc_hosts() -> List[Dict[str, Any]]:
    default_entries = {
        ("127.0.0.1", "localhost"),
        ("::1", "localhost"),
        ("255.255.255.255", "broadcasthost"),
    }
    entries: List[Dict[str, Any]] = []
    try:
        with open("/etc/hosts", "r", encoding="utf-8", errors="ignore") as f:
            for raw in f:
                line = raw.split("#", 1)[0].strip()
                if not line:
                    continue
                parts = line.split()
                if len(parts) < 2:
                    continue
                ip = parts[0]
                for host in parts[1:]:
                    if (ip, host.lower()) not in default_entries:
                        entries.append({"ip": ip, "host": host})
    except OSError:
        pass
    return entries


def route_get_ip(ip_str: str) -> Dict[str, str]:
    clean_ip = normalize_ip_address(ip_str, allow_zone=False)
    if clean_ip is None:
        return {"target": ip_str, "interface": "", "gateway": "", "destination": ""}
    rc, out, _ = run_cmd(["route", "-n", "get", clean_ip], timeout=3.0)
    res = {"target": clean_ip, "interface": "", "gateway": "", "destination": ""}
    if rc == 0:
        for line in out.splitlines():
            for key in ("interface", "gateway", "destination"):
                m = re.match(rf"^\s*{key}:\s*(\S+)", line)
                if m:
                    res[key] = m.group(1)
    return res


def detect_network_processes() -> Dict[str, List[Dict[str, Any]]]:
    rc, out, _ = run_cmd(["ps", "-eo", "pid,ppid,user,args"], timeout=5.0)
    tun_procs: List[Dict[str, Any]] = []
    other_net_procs: List[Dict[str, Any]] = []
    seen = set()

    if rc != 0:
        return {"tun_kernels": [], "security_and_apps": []}

    for line in out.splitlines()[1:]:
        parts = line.strip().split(None, 3)
        if len(parts) < 4:
            continue
        pid, ppid, user, args = parts
        low = args.lower()
        if any(skip in low for skip in ("--type=renderer", "--type=gpu-process", "crashpad_handler", "net-env", "trace-domain")):
            continue

        matched_kernel = None
        matched_role = None
        for pattern, label, role in TUN_KERNEL_PATTERNS:
            if re.search(pattern, low):
                matched_kernel = label
                matched_role = role
                break

        if not matched_kernel:
            continue

        app_match = re.search(r"(/Applications/[^/]+\.app)", args)
        app_name = os.path.basename(app_match.group(1)) if app_match else ""
        key = (matched_kernel, app_name, user)
        if key in seen:
            continue
        seen.add(key)

        executable = os.path.basename(args.split(None, 1)[0]) if args.strip() else ""
        item = {
            "pid": pid,
            "ppid": ppid,
            "user": user,
            "kernel": matched_kernel,
            "role": matched_role,
            "app": app_name,
            "executable": executable,
        }
        if matched_role in ("proxy_tun", "vpn_tun"):
            tun_procs.append(item)
        else:
            other_net_procs.append(item)

    # Deduplicate security_and_apps by kernel, preferring entries that resolved an .app bundle
    by_kernel: Dict[str, Dict[str, Any]] = {}
    for item in other_net_procs:
        k = item["kernel"]
        if k not in by_kernel or (item["app"] and not by_kernel[k]["app"]):
            by_kernel[k] = item

    return {"tun_kernels": tun_procs, "security_and_apps": list(by_kernel.values())}


def analyze_tun_interfaces(ifaces: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    tun_ifaces = [
        i for i in ifaces
        if re.match(r"^(utun|tun|ppp|ipsec)\d+", i["name"]) and i["ipv4"]
    ]
    if not tun_ifaces:
        return []

    rc, rt_out, _ = run_cmd(["netstat", "-rn", "-f", "inet"], timeout=5.0)
    routes_by_if: Dict[str, List[Tuple[str, str]]] = {}
    if rc == 0:
        for line in rt_out.splitlines():
            cols = line.split()
            if len(cols) >= 4 and re.match(r"^(utun|tun|ppp|ipsec)\d+", cols[3]):
                routes_by_if.setdefault(cols[3], []).append((cols[0], cols[1]))

    probes = {
        "public_cf": "1.1.1.1",
        "public_ali": "223.5.5.5",
        "public_ggl": "8.8.8.8",
        "priv_10": "10.0.0.1",
        "priv_172": "172.16.0.1",
        "priv_192": "192.168.1.1",
        "fake_ip": "198.18.0.10",
    }
    probe_results: Dict[str, Dict[str, str]] = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=len(probes)) as pool:
        futs = {k: pool.submit(route_get_ip, v) for k, v in probes.items()}
        for k, fut in futs.items():
            probe_results[k] = fut.result()

    procs = detect_network_processes()
    results: List[Dict[str, Any]] = []

    for iface in tun_ifaces:
        name = iface["name"]
        ips = [x["ip"] for x in iface["ipv4"]]
        routes = routes_by_if.get(name, [])
        is_fake_ip_tun = any(classify_ip(ip)["is_fake_ip"] for ip in ips)

        captures_public = all(probe_results[k]["interface"] == name for k in ("public_cf", "public_ali", "public_ggl"))
        captures_some_public = any(probe_results[k]["interface"] == name for k in ("public_cf", "public_ali", "public_ggl"))

        bypassed_priv = []
        captured_priv = []
        for label, key in [("10.0.0.0/8", "priv_10"), ("172.16.0.0/12", "priv_172"), ("192.168.0.0/16", "priv_192")]:
            if probe_results[key]["interface"] == name:
                captured_priv.append(label)
            else:
                bypassed_priv.append(f"{label}->{probe_results[key]['interface'] or 'direct'}")

        if captures_public and not captured_priv:
            policy_summary = (
                f"接管全部公网 IP 段（{len(routes)} 条路由），放行全部 RFC1918 内网段（"
                + "、".join(bypassed_priv)
                + "）"
            )
        elif captures_public and captured_priv:
            policy_summary = f"接管公网及部分内网段（接管: {', '.join(captured_priv)}；放行: {', '.join(bypassed_priv) or '无'}）"
        elif captures_some_public:
            policy_summary = f"部分公网分流接管（{len(routes)} 条路由）"
        elif captured_priv:
            policy_summary = f"企业/内网 VPN 隧道模式（仅接管内网段: {', '.join(captured_priv)}，公网直连）"
        elif routes:
            policy_summary = f"定向路由接管（{len(routes)} 条路由: {', '.join(r[0] for r in routes[:6])}）"
        else:
            policy_summary = "已创建虚拟网卡，但当前无活跃路由指向该接口"

        if is_fake_ip_tun or captures_public:
            candidates = [p for p in procs["tun_kernels"] if p["role"] == "proxy_tun"] or procs["tun_kernels"]
        else:
            candidates = [p for p in procs["tun_kernels"] if p["role"] == "vpn_tun"] or procs["tun_kernels"]

        owner_desc = "未识别（可能是系统扩展或无权限可见进程）"
        if candidates:
            top = candidates[0]
            parts = []
            if top["app"]:
                parts.append(top["app"])
            parts.append(f"内核: {top['kernel']}")
            parts.append(f"PID {top['pid']} / {top['user']}")
            owner_desc = " | ".join(parts)

        results.append(
            {
                "interface": name,
                "ips": ips,
                "is_fake_ip_tun": is_fake_ip_tun,
                "route_count": len(routes),
                "captures_public": captures_public,
                "captured_private": captured_priv,
                "bypassed_private": bypassed_priv,
                "policy_summary": policy_summary,
                "owner_summary": owner_desc,
                "owner_candidates": candidates,
            }
        )

    return results


def _pick_best_ipv6(ipv6_list: List[Dict[str, Any]]) -> Tuple[str, str]:
    if not ipv6_list:
        return "", ""
    def rank(item: Dict[str, Any]) -> Tuple[int, str]:
        low = item["display"].lower()
        if low.startswith("fe80:"):
            return (2, low)
        if low.startswith(("fc", "fd")):
            return (1, low)
        return (0, low)
    best = sorted(ipv6_list, key=rank)[0]
    return best["display"], best["ip"]


def collect_local_env(include_egress: bool = True, fast_egress: bool = False) -> Dict[str, Any]:
    default_rt = parse_default_route()
    ifaces = parse_interfaces()
    dns_cfg = parse_dns_config()
    proxy_cfg = parse_system_proxy()
    hosts_entries = parse_etc_hosts()
    tuns = analyze_tun_interfaces(ifaces)
    procs = detect_network_processes()

    lan_iface = default_rt.get("interface", "")
    lan_ip = ""
    lan_cidr = ""
    lan_ipv6 = ""
    lan_ipv6_scoped = ""
    lan_mac = ""
    for i in ifaces:
        if i["name"] == lan_iface:
            if i["ipv4"]:
                lan_ip = i["ipv4"][0]["ip"]
                prefix = i["ipv4"][0]["prefix"]
                lan_cidr = f"{lan_ip}/{prefix}" if prefix is not None else lan_ip
            lan_ipv6, lan_ipv6_scoped = _pick_best_ipv6(i.get("ipv6", []))
            lan_mac = i.get("mac", "")
            break

    egress = probe_egress_ips(fast=fast_egress) if include_egress else None

    return {
        "lan": {
            "interface": lan_iface,
            "ip": lan_ip,
            "cidr": lan_cidr,
            "ipv6": lan_ipv6,
            "ipv6_scoped": lan_ipv6_scoped,
            "gateway": default_rt.get("gateway", ""),
            "mac": lan_mac,
        },
        "dns": dns_cfg,
        "proxy": proxy_cfg,
        "hosts_custom": hosts_entries,
        "tuns": tuns,
        "security_and_apps": procs["security_and_apps"],
        "egress": egress,
    }


def redact_local_env(env: Dict[str, Any]) -> Dict[str, Any]:
    """Return a deep copy of local_env with personal/local network identifiers redacted for sharing."""
    out = json.loads(json.dumps(env))
    lan = out.get("lan") or {}
    if lan.get("ip"):
        lan["ip"] = "<redacted-lan-ip>"
    if lan.get("cidr"):
        lan["cidr"] = "<redacted-lan-cidr>"
    if lan.get("ipv6"):
        lan["ipv6"] = "<redacted-lan-ipv6>"
    if lan.get("ipv6_scoped"):
        lan["ipv6_scoped"] = "<redacted-lan-ipv6>"
    if lan.get("gateway"):
        lan["gateway"] = "<redacted-gateway>"
    if lan.get("mac"):
        lan["mac"] = "<redacted-mac>"

    dns = out.get("dns") or {}
    for resolver in [dns.get("primary")] + list(dns.get("resolvers") or []):
        if not isinstance(resolver, dict):
            continue
        if resolver.get("nameservers"):
            resolver["nameservers"] = ["<redacted-dns>" for _ in resolver["nameservers"]]
        if resolver.get("search_domains"):
            resolver["search_domains"] = ["<redacted-domain>" for _ in resolver["search_domains"]]
        if resolver.get("domain"):
            resolver["domain"] = "<redacted-domain>"

    proxy = out.get("proxy") or {}
    if proxy.get("pac_url"):
        proxy["pac_url"] = "<redacted-pac-url>"
    if proxy.get("exceptions"):
        proxy["exceptions"] = ["<redacted>"]
    if isinstance(proxy.get("env_proxies"), dict):
        proxy["env_proxies"] = {k: "<redacted-proxy>" for k in proxy["env_proxies"]}

    hosts = out.get("hosts_custom") or []
    if hosts:
        out["hosts_custom"] = [{"ip": "<redacted-ip>", "host": f"<redacted-host-{i + 1}>"} for i in range(len(hosts))]

    for tun in out.get("tuns") or []:
        if tun.get("owner_summary"):
            tun["owner_summary"] = re.sub(r"PID\s+\d+\s*/\s*\S+", "PID <redacted> / <redacted-user>", tun["owner_summary"])
        for cand in tun.get("owner_candidates") or []:
            if cand.get("user"):
                cand["user"] = "<redacted-user>"
            if cand.get("pid"):
                cand["pid"] = "<redacted>"
            if cand.get("ppid"):
                cand["ppid"] = "<redacted>"

    egress = out.get("egress")
    if isinstance(egress, dict):
        for grp in ("domestic", "global"):
            if isinstance(egress.get(grp), dict) and egress[grp].get("ip"):
                egress[grp]["ip"] = f"<redacted-{grp}-ip>"
        if egress.get("domestic_ips"):
            egress["domestic_ips"] = ["<redacted-domestic-ip>" for _ in egress["domestic_ips"]]
        if egress.get("global_ips"):
            egress["global_ips"] = ["<redacted-global-ip>" for _ in egress["global_ips"]]
        for src in egress.get("sources") or []:
            if src.get("ip"):
                src["ip"] = f"<redacted-{src.get('group', 'public')}-ip>"

    return out


# ---------------------------------------------------------------------------
# DNS / DoH / CDN / TLS helpers for trace-domain
# ---------------------------------------------------------------------------

def query_doh(domain: str, provider: str = "alidns", timeout: float = 5.0) -> Dict[str, Any]:
    if not is_safe_hostname(domain):
        return {"ok": False, "provider": provider, "error": "invalid hostname", "cnames": [], "ips": []}
    if provider == "alidns":
        url = f"https://dns.alidns.com/resolve?name={urllib.parse.quote(domain, safe='')}&type=A"
    else:
        url = f"https://dns.google/resolve?name={urllib.parse.quote(domain, safe='')}&type=A"

    raw, err = http_get_text(url, timeout=timeout)
    if not raw:
        return {"ok": False, "provider": provider, "error": err or "failed", "cnames": [], "ips": []}
    try:
        data = json.loads(raw)
        cnames: List[str] = []
        ips: List[str] = []
        for ans in data.get("Answer", []) or []:
            rtype = ans.get("type")
            val = str(ans.get("data", "")).rstrip(".")
            if rtype == 5 and val:
                cnames.append(val)
            elif rtype == 1 and val:
                ips.append(val)
        return {
            "ok": True,
            "provider": provider,
            "status": data.get("Status"),
            "cnames": cnames,
            "ips": ips,
            "comment": data.get("Comment", ""),
        }
    except Exception as exc:
        return {"ok": False, "provider": provider, "error": str(exc), "cnames": [], "ips": []}


def query_local_dns(domain: str) -> Dict[str, Any]:
    if not is_safe_hostname(domain):
        return {
            "sys_ips": [],
            "dig_ips": [],
            "effective_ips": [],
            "cnames": [],
            "is_authoritative": False,
            "dns_server": "",
        }
    rc_ds, out_ds, _ = run_cmd(["dscacheutil", "-q", "host", "-a", "name", domain], timeout=5.0)
    sys_ips: List[str] = []
    if rc_ds == 0:
        for line in out_ds.splitlines():
            m = re.match(r"^\s*ip_address:\s*(\S+)", line)
            if m:
                sys_ips.append(m.group(1))

    rc_dig, out_dig, _ = run_cmd(["dig", "+noall", "+answer", "+comments", "+stats", "--", domain], timeout=5.0)
    dig_ips: List[str] = []
    dig_cnames: List[str] = []
    is_authoritative = False
    server_ip = ""
    if rc_dig == 0:
        for line in out_dig.splitlines():
            if ";; flags:" in line and " aa" in line.split(";")[2]:
                is_authoritative = True
            m_srv = re.search(r";;\s*SERVER:\s*([^#\s]+)", line)
            if m_srv:
                server_ip = m_srv.group(1)
            if line and not line.startswith(";"):
                cols = line.split()
                if len(cols) >= 5:
                    rtype = cols[3].upper()
                    rdata = cols[4].rstrip(".")
                    if rtype == "A":
                        dig_ips.append(rdata)
                    elif rtype == "CNAME":
                        dig_cnames.append(rdata)

    effective_ips = sys_ips or dig_ips
    return {
        "sys_ips": sys_ips,
        "dig_ips": dig_ips,
        "effective_ips": effective_ips,
        "cnames": dig_cnames,
        "is_authoritative": is_authoritative,
        "dns_server": server_ip,
    }


def decode_pop_city(code: str) -> str:
    if not code:
        return ""
    iata = code[:3].upper()
    city = POP_CITY_MAP.get(iata, "")
    return f"{code} ({city})" if city else code


def fingerprint_cdn_and_origin(headers: Dict[str, str], public_cnames: List[str], public_ips: List[str]) -> Dict[str, Any]:
    h = {k.lower(): v for k, v in headers.items()}
    server = h.get("server", "")
    via = h.get("via", "")
    cdn = ""
    pop = ""
    cache_status = ""
    origin = ""
    evidence: List[str] = []

    if "cf-ray" in h or server.lower() == "cloudflare":
        cdn = "Cloudflare"
        cf_ray = h.get("cf-ray", "")
        if "-" in cf_ray:
            pop = decode_pop_city(cf_ray.rsplit("-", 1)[-1])
        cache_status = h.get("cf-cache-status", "")
        evidence.append(f"cf-ray={cf_ray}")
        if cache_status:
            evidence.append(f"cf-cache-status={cache_status}")
    elif "x-amz-cf-pop" in h or "cloudfront" in via.lower() or any("cloudfront.net" in c for c in public_cnames):
        cdn = "AWS CloudFront"
        if "x-amz-cf-pop" in h:
            pop = decode_pop_city(h["x-amz-cf-pop"])
            evidence.append(f"x-amz-cf-pop={h['x-amz-cf-pop']}")
        if "x-cache" in h:
            cache_status = h["x-cache"]
            evidence.append(f"x-cache={cache_status}")
    elif "eagleid" in h or any(k.startswith(("ali-swift", "x-swift")) for k in h) or any(
        any(s in c for s in ("kunlun", "alikunlun", "alicdn", "cdngslb")) for c in public_cnames
    ):
        cdn = "阿里云 CDN"
        cache_status = h.get("x-cache", "") or h.get("x-swift-cachetime", "")
        if "eagleid" in h:
            evidence.append(f"eagleid={h['eagleid']}")
    elif "x-nws-log-uuid" in h or "x-daa-tunnel" in h or "eo-log-uuid" in h or any(
        any(s in c for s in ("dnsv1.com", "tdnsv", "qcloudcdn")) for c in public_cnames
    ):
        cdn = "腾讯云 CDN / EdgeOne"
        cache_status = h.get("x-cache-lookup", "") or h.get("eo-cache-status", "")
    elif "x-served-by" in h and "cache-" in h["x-served-by"]:
        cdn = "Fastly"
        m_pop = re.search(r"cache-([a-z]{3})", h["x-served-by"].lower())
        if m_pop:
            pop = decode_pop_city(m_pop.group(1).upper())
        cache_status = h.get("x-cache", "")
    elif any(k.startswith(("x-akamai", "akamai")) for k in h) or "akamaighost" in server.lower():
        cdn = "Akamai"
        cache_status = h.get("x-cache", "")
    elif "x-vercel-id" in h:
        cdn = "Vercel Edge Network"
        m_pop = re.match(r"([a-z]{3})\d*::", h["x-vercel-id"].lower())
        if m_pop:
            pop = decode_pop_city(m_pop.group(1).upper())
        cache_status = h.get("x-vercel-cache", "")

    origin_parts: List[str] = []
    if "x-oss-request-id" in h:
        origin_parts.append("阿里云 OSS")
    if server.lower() == "amazons3" or "x-amz-bucket-region" in h:
        region = h.get("x-amz-bucket-region", "")
        origin_parts.append(f"Amazon S3 ({region})" if region else "Amazon S3")
    if "x-render-origin-server" in h:
        rv = h["x-render-origin-server"]
        origin_parts.append("Render" if rv.lower() == "render" else f"Render ({rv})")
    if "x-powered-by" in h:
        origin_parts.append(h["x-powered-by"])
    if server and server.lower() not in ("cloudflare", "amazons3"):
        origin_parts.insert(0, server)

    origin = " + ".join(dict.fromkeys(origin_parts)) if origin_parts else (server or "未知")

    if not cdn:
        cc = h.get("cache-control", "")
        cdn_summary = f"无明显第三方 CDN 缓存 ({f'cache-control: {cc}' if cc else '直连源站/反代'})"
    else:
        pieces = [cdn]
        if pop:
            pieces.append(f"节点 {pop}")
        if cache_status:
            pieces.append(f"缓存: {cache_status}")
        cdn_summary = " | ".join(pieces)

    return {
        "has_cdn": bool(cdn),
        "cdn": cdn or "无",
        "pop": pop,
        "cache_status": cache_status,
        "origin": origin,
        "server": server,
        "summary": cdn_summary,
        "evidence": evidence,
    }


def inspect_tls_cert(sni_host: str, connect_ip: str, port: int = 443, timeout: float = 6.0) -> Dict[str, Any]:
    clean_ip = normalize_ip_address(connect_ip, allow_zone=False)
    if not is_safe_hostname(sni_host) or clean_ip is None or not (1 <= int(port) <= 65535):
        return {"ok": False, "error": "invalid TLS target"}
    target = f"[{clean_ip}]:{port}" if ":" in clean_ip else f"{clean_ip}:{port}"
    rc, out, err = run_cmd(
        ["openssl", "s_client", "-servername", sni_host, "-connect", target],
        timeout=timeout,
        stdin_text="",
    )
    if "BEGIN CERTIFICATE" not in out:
        return {"ok": False, "error": err.strip() or "TLS handshake failed"}

    rc2, cert_out, _ = run_cmd(
        ["openssl", "x509", "-noout", "-subject", "-issuer", "-dates"],
        timeout=4.0,
        stdin_text=out,
    )
    if rc2 != 0:
        return {"ok": False, "error": "x509 parse failed"}

    info: Dict[str, Any] = {"ok": True, "subject": "", "issuer": "", "not_before": "", "not_after": ""}
    for line in cert_out.splitlines():
        if line.startswith("subject="):
            info["subject"] = line.split("=", 1)[1].strip()
        elif line.startswith("issuer="):
            info["issuer"] = line.split("=", 1)[1].strip()
        elif line.startswith("notBefore="):
            info["not_before"] = line.split("=", 1)[1].strip()
        elif line.startswith("notAfter="):
            info["not_after"] = line.split("=", 1)[1].strip()

    low_issuer = info["issuer"].lower()
    info["is_public_ca"] = any(k in low_issuer for k in PUBLIC_CA_KEYWORDS)
    return info
