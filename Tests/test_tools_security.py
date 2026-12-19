#!/usr/bin/env python3
"""Offline unit tests for RouteLens CLI security and privacy hardening."""
import importlib.machinery
import importlib.util
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

TOOLS_DIR = Path(__file__).resolve().parents[1] / "tools"
sys.path.insert(0, str(TOOLS_DIR))

import net_common  # noqa: E402


def load_script(name: str):
    path = TOOLS_DIR / name
    loader = importlib.machinery.SourceFileLoader(name.replace("-", "_"), str(path))
    spec = importlib.util.spec_from_loader(loader.name, loader)
    assert spec is not None
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


trace_domain = load_script("trace-domain")


class ToolsSecurityTests(unittest.TestCase):
    def test_parse_target_allows_http_https_and_rejects_other_schemes(self):
        parsed = trace_domain.parse_target("example.com")
        self.assertEqual(parsed["scheme"], "https")
        self.assertEqual(parsed["host"], "example.com")
        self.assertEqual(parsed["url"], "https://example.com/")

        parsed_http = trace_domain.parse_target("http://cdn.example.com:8080/a?b=1")
        self.assertEqual(parsed_http["scheme"], "http")
        self.assertEqual(parsed_http["port"], 8080)
        self.assertEqual(parsed_http["url"], "http://cdn.example.com:8080/a?b=1")

        for bad in (
            "file:///etc/passwd",
            "gopher://127.0.0.1:70/",
            "ftp://example.com/file",
            "-h",
            "--json",
            "https://-bad.example.com/",
            "example.com extra",
            "example.com\nnewline",
        ):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                trace_domain.parse_target(bad)

    def test_mask_proxy_url_redacts_credentials_and_pac_query_tokens(self):
        self.assertEqual(
            net_common.mask_proxy_url("https://secret.example/proxy.pac?token=private#frag"),
            "https://secret.example/proxy.pac?***#***",
        )
        self.assertEqual(
            net_common.mask_proxy_url("http://alice:s3cr3t@proxy.example:8080/path?key=abc"),
            "http://alice:***@proxy.example:8080/path?***",
        )
        self.assertEqual(
            net_common.mask_proxy_url("http://127.0.0.1:7890"),
            "http://127.0.0.1:7890",
        )

    def test_lookup_ip_geo_rejects_zone_injection_and_normalizes(self):
        with patch.object(net_common, "http_get_text") as mock_get:
            res = net_common.lookup_ip_geo("1.1.1.1%../../../etc/passwd")
            self.assertEqual(res["type"], "invalid")
            mock_get.assert_not_called()

        with patch.object(net_common, "http_get_text", return_value=('{"country":"US","region":"CA","city":"LA","org":"AS13335 Cloudflare"}', None)) as mock_get:
            net_common._IP_GEO_CACHE.clear()
            res = net_common.lookup_ip_geo("1.1.1.1")
            self.assertEqual(res["type"], "public")
            mock_get.assert_called_once_with("https://ipinfo.io/1.1.1.1/json", timeout=5.0)

    def test_http_get_text_and_probe_http_restrict_curl_protocols(self):
        with patch.object(net_common, "run_cmd", return_value=(0, "{}", "")) as mock_run:
            net_common.http_get_text("https://example.com/")
            cmd = mock_run.call_args[0][0]
            self.assertIn("--proto", cmd)
            self.assertIn("=http,https", cmd)
            self.assertIn("--proto-redir", cmd)
            self.assertEqual(cmd[-2:], ["--", "https://example.com/"])

        with patch.object(trace_domain, "run_cmd", return_value=(0, "", "")) as mock_run:
            trace_domain.probe_http("https://example.com/")
            cmd = mock_run.call_args[0][0]
            self.assertIn("--proto", cmd)
            self.assertIn("=http,https", cmd)
            self.assertIn("--proto-redir", cmd)
            self.assertEqual(cmd[-2:], ["--", "https://example.com/"])

    def test_analyze_domain_respects_no_doh(self):
        fake_env = {
            "lan": {"interface": "en0", "ip": "192.168.1.20", "gateway": "192.168.1.1"},
            "dns": {"primary": {"nameservers": ["192.168.1.1"]}},
            "proxy": {"http_enabled": False, "https_enabled": False, "socks_enabled": False, "env_proxies": {}},
            "hosts_custom": [],
            "tuns": [],
            "egress": {"domestic": {"ok": True, "ip": "203.0.113.10", "location": "Test"}, "global": {"ok": True, "ip": "203.0.113.10", "location": "Test"}, "is_split_egress": False},
        }
        with patch.object(trace_domain, "query_doh") as mock_doh, \
             patch.object(trace_domain, "query_local_dns", return_value={"sys_ips": ["10.0.0.5"], "dig_ips": [], "effective_ips": ["10.0.0.5"], "cnames": [], "is_authoritative": False, "dns_server": "192.168.1.1"}), \
             patch.object(trace_domain, "route_get_ip", return_value={"interface": "en0", "gateway": "192.168.1.1"}), \
             patch.object(trace_domain, "probe_http", return_value={"ok": True, "headers": {}, "metrics": {"remote_ip": "10.0.0.5", "http_code": "200"}}), \
             patch.object(trace_domain, "probe_ping", return_value=1.0), \
             patch.object(trace_domain, "inspect_tls_cert", return_value={"ok": False, "error": "skipped"}), \
             patch.object(trace_domain, "lookup_ip_geo", return_value={"type": "private", "summary": "内网私网 IP (RFC1918)"}):
            item = trace_domain.analyze_domain("intranet.example.internal", fake_env, do_trace=False, use_doh=False)
            mock_doh.assert_not_called()
            self.assertIn("--no-doh", item["public_dns"])

    def test_redact_local_env_strips_sensitive_fields(self):
        sample = {
            "lan": {"interface": "en0", "ip": "192.168.1.20", "cidr": "192.168.1.20/24", "ipv6": "fe80::1", "ipv6_scoped": "fe80::1%en0", "gateway": "192.168.1.1", "mac": "aa:bb:cc:dd:ee:ff"},
            "dns": {"primary": {"nameservers": ["10.0.0.53"], "search_domains": ["corp.internal"], "domain": ""}, "resolvers": []},
            "proxy": {"pac_enabled": True, "pac_url": "https://pac.example/p.pac?***", "exceptions": ["*.corp"], "env_proxies": {"HTTPS_PROXY": "http://127.0.0.1:7890"}},
            "hosts_custom": [{"ip": "10.0.0.9", "host": "secret.internal"}],
            "tuns": [{"interface": "utun4", "owner_summary": "Proxy.app | 内核: mihomo | PID 1234 / alice", "owner_candidates": [{"pid": "1234", "ppid": "1", "user": "alice"}]}],
            "egress": {"domestic": {"ok": True, "ip": "203.0.113.10"}, "global": {"ok": True, "ip": "198.51.100.20"}, "domestic_ips": ["203.0.113.10"], "global_ips": ["198.51.100.20"], "sources": [{"group": "domestic", "ip": "203.0.113.10"}]},
        }
        redacted = net_common.redact_local_env(sample)
        dumped = str(redacted)
        for leaked in ("192.168.1.20", "aa:bb:cc:dd:ee:ff", "corp.internal", "secret.internal", "alice", "203.0.113.10", "198.51.100.20", "pac.example"):
            self.assertNotIn(leaked, dumped)


if __name__ == "__main__":
    unittest.main()
