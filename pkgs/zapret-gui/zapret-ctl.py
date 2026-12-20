#!@python@
"""Backend for zapret-gui: Zapret, Happ (happd), and built-in sing-box VPN."""
import base64
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
import hashlib
import json
import os
import re
import socket
import subprocess
import sys
import time
import urllib.parse
import urllib.request

SYSTEMCTL = "@systemctl@"
JOURNALCTL = "@journalctl@"
SINGBOX = "@singbox@"
DEFAULT_STRATEGY = "@defaultStrategy@"

UNIT = "zapret-discord-youtube.service"
HAPP_UNIT = "happd.service"
SB_UNIT = "zapret-vpn.service"

STATE_DIR = "/var/lib/zapret-discord-youtube"
STATE_FILE = f"{STATE_DIR}/state.json"
CONFIG_FILE = f"{STATE_DIR}/config"
NO_AUTOSTART = f"{STATE_DIR}/no-autostart"

SB_DIR = "/var/lib/zapret-vpn"
SB_CONFIG = f"{SB_DIR}/config.json"
SB_ACTIVE = f"{SB_DIR}/active.json"
SB_AUTOSTART = f"{SB_DIR}/autostart"

# user-editable hostlists redirected from the read-only store into STATE_DIR
LISTS = ("list-general-user.txt", "list-exclude-user.txt", "ipset-exclude-user.txt")
GAME_MODES = ("off", "all", "tcp", "udp")
WS_MODES = ("ws-disorder", "ws-disorder2", "ws-fake", "disabled")
LIST_LINE = re.compile(r"^[A-Za-z0-9.*_:/-]+$")

URI_SCHEME_RE = re.compile(r"^(vless|vmess|trojan|ss|hysteria2|hy2)://", re.I)
ALLOWED_OUTBOUND_TYPES = ("vless", "vmess", "trojan", "shadowsocks", "hysteria2")
ALLOWED_OUTBOUND_KEYS = {
    "type", "server", "server_port", "uuid", "password", "method", "flow",
    "security", "alter_id", "packet_encoding", "tls", "transport", "obfs",
    "up_mbps", "down_mbps",
}


def run(*cmd):
    return subprocess.run(cmd, capture_output=True, text=True).stdout.strip()


def read_int(path):
    try:
        with open(path) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return 0


def write_atomic(path, text, mode=0o644):
    tmp = path + ".tmp"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, mode)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
    except Exception:
        if os.path.exists(tmp):
            os.remove(tmp)
        raise
    os.chmod(tmp, mode)
    os.replace(tmp, path)


def write_private(path, text):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, mode=0o700, exist_ok=True)
    write_atomic(path, text, mode=0o600)


def b64dec(s):
    s = "".join(s.split()).replace("-", "+").replace("_", "/")
    pad = (-len(s)) % 4
    if pad:
        s += "=" * pad
    return base64.b64decode(s).decode("utf-8", errors="strict")


def b64enc(text):
    return base64.b64encode(text.encode("utf-8")).decode("ascii")


def zapret_base():
    base = os.environ.get("ZAPRET_BASE")
    if not base:
        env = run(SYSTEMCTL, "show", "-p", "Environment", "--value", UNIT)
        base = next((kv.split("=", 1)[1] for kv in env.split() if kv.startswith("ZAPRET_BASE=")), "")
    if not base.startswith("/nix/store/") or not os.path.isdir(f"{base}/configs"):
        sys.exit(f"zapret-ctl: cannot find ZAPRET_BASE (got {base!r})")
    return base


def strategies(base):
    return sorted(f for f in os.listdir(f"{base}/configs") if os.path.isfile(f"{base}/configs/{f}"))


def load_state():
    state = {"strategy": DEFAULT_STRATEGY, "gameFilter": "off", "youtubeWs": "ws-disorder", "ipv6": False}
    try:
        with open(STATE_FILE) as f:
            state.update(json.load(f))
    except (OSError, ValueError):
        pass
    return state


def read_list(base, name):
    for path in (f"{STATE_DIR}/{name}", f"{base}/hostlists/{name}"):
        try:
            with open(path) as f:
                return f.read()
        except OSError:
            pass
    return ""


def require_root():
    if os.geteuid() != 0:
        sys.exit("zapret-ctl: this command needs root (run via pkexec)")
    os.makedirs(STATE_DIR, mode=0o755, exist_ok=True)


def sync_config():
    """Build STATE_DIR/config from the selected strategy. Runs in the unit's ExecStartPre."""
    require_root()
    base, state = zapret_base(), load_state()
    name = state["strategy"] if state["strategy"] in strategies(base) else DEFAULT_STRATEGY
    with open(f"{base}/configs/{name}") as f:
        text = f.read()

    for lst in LISTS:
        if not os.path.exists(f"{STATE_DIR}/{lst}"):
            write_atomic(f"{STATE_DIR}/{lst}", read_list(base, lst))
        text = text.replace(f"$ZAPRET_BASE/hostlists/{lst}", f"{STATE_DIR}/{lst}")
    for flag in (".game_filter.enabled", ".youtube_ws.enabled"):
        text = text.replace(f"$ZAPRET_BASE/hostlists/{flag}", f"{STATE_DIR}/{flag}")

    game = f"{STATE_DIR}/.game_filter.enabled"
    if state["gameFilter"] in ("all", "tcp", "udp"):
        write_atomic(game, state["gameFilter"] + "\n")
    elif os.path.exists(game):
        os.remove(game)
    write_atomic(f"{STATE_DIR}/.youtube_ws.enabled", f"mode={state['youtubeWs']}\n")

    ipv6 = "DISABLE_IPV6=0" if state["ipv6"] else "DISABLE_IPV6=1"
    text, n = re.subn(r"^DISABLE_IPV6=.*$", ipv6, text, flags=re.M)
    if not n:
        text += f"\n{ipv6}\n"
    write_atomic(CONFIG_FILE, text)


# ---------- built-in sing-box VPN helpers ----------

def user_vpn_path():
    cfg_root = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(cfg_root, "zapret-gui", "vpn.json")


def load_user_vpn():
    data = {"mode": "tun", "ruDirect": True, "selectedId": "", "nodes": [], "subs": []}
    try:
        with open(user_vpn_path(), encoding="utf-8") as f:
            loaded = json.load(f)
        if isinstance(loaded, dict):
            data.update(loaded)
    except (OSError, ValueError):
        pass
    if data.get("mode") not in ("tun", "proxy"):
        data["mode"] = "tun"
    data["ruDirect"] = bool(data.get("ruDirect", True))
    if not isinstance(data.get("nodes"), list):
        data["nodes"] = []
    if not isinstance(data.get("subs"), list):
        data["subs"] = []
    return data


def save_user_vpn(data):
    write_private(user_vpn_path(), json.dumps(data, ensure_ascii=False, indent=2))


def mask_url(url):
    try:
        u = urllib.parse.urlsplit(url)
        tail = url[-4:] if len(url) > 12 else ""
        return f"{u.scheme}://{u.netloc}/…{tail}"
    except ValueError:
        return url[:28] + "…"


def parse_tls_and_transport(qs, host, default_tls=False):
    out = {}
    sec = (qs.get("security") or ("tls" if default_tls else "none")).lower()
    if sec in ("tls", "reality"):
        tls = {"enabled": True}
        sni = qs.get("sni") or qs.get("peer") or qs.get("host") or host
        if sni:
            tls["server_name"] = sni
        if str(qs.get("insecure") or qs.get("allowInsecure") or "").lower() in ("1", "true"):
            tls["insecure"] = True
        alpn = qs.get("alpn")
        if alpn:
            items = [x.strip() for x in str(alpn).split(",") if x.strip()]
            if items:
                tls["alpn"] = items
        fp = qs.get("fp") or ("chrome" if sec == "reality" else "")
        if fp:
            tls["utls"] = {"enabled": True, "fingerprint": fp}
        if sec == "reality":
            pbk = qs.get("pbk") or ""
            if not pbk:
                raise ValueError("reality: отсутствует pbk")
            tls["reality"] = {"enabled": True, "public_key": pbk, "short_id": qs.get("sid") or ""}
        out["tls"] = tls

    net = (qs.get("type") or "tcp").lower()
    if net == "ws":
        tr = {"type": "ws", "path": qs.get("path") or "/"}
        if qs.get("host"):
            tr["headers"] = {"Host": qs["host"]}
        out["transport"] = tr
    elif net == "httpupgrade":
        tr = {"type": "httpupgrade", "path": qs.get("path") or "/"}
        if qs.get("host"):
            tr["host"] = qs["host"]
        out["transport"] = tr
    elif net == "grpc":
        out["transport"] = {"type": "grpc", "service_name": qs.get("serviceName") or qs.get("path") or ""}
    elif net in ("http", "h2"):
        tr = {"type": "http", "path": qs.get("path") or "/"}
        if qs.get("host"):
            tr["host"] = [qs["host"]]
        out["transport"] = tr
    return out


def parse_uri(raw, sub_id=""):
    raw = raw.strip()
    m = URI_SCHEME_RE.match(raw)
    if not m:
        raise ValueError("неподдерживаемая схема ссылки")
    scheme = m.group(1).lower()
    node_id = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:12]

    if scheme == "vmess":
        body = raw[len("vmess://"):].split("#", 1)[0]
        d = json.loads(b64dec(body))
        host = str(d.get("add") or "").strip()
        port = int(d.get("port") or 0)
        uuid = str(d.get("id") or "").strip()
        if not host or not (1 <= port <= 65535) or not uuid:
            raise ValueError("vmess: некорректные host/port/id")
        ob = {
            "type": "vmess",
            "server": host,
            "server_port": port,
            "uuid": uuid,
            "security": str(d.get("scy") or "auto"),
            "alter_id": int(d.get("aid") or 0),
        }
        vqs = {
            "security": "tls" if str(d.get("tls") or "").lower() == "tls" else "none",
            "sni": str(d.get("sni") or d.get("host") or host),
            "fp": str(d.get("fp") or ""),
            "alpn": str(d.get("alpn") or ""),
            "type": str(d.get("net") or "tcp"),
            "path": str(d.get("path") or "/"),
            "host": str(d.get("host") or ""),
        }
        ob.update(parse_tls_and_transport(vqs, host, default_tls=False))
        name = str(d.get("ps") or "").strip() or f"{host}:{port}"
        proto = "VMESS"

    elif scheme == "ss":
        body, _, frag = raw[len("ss://"):].partition("#")
        name = urllib.parse.unquote(frag).strip()
        body_no_q = body.partition("?")[0]
        if "@" in body_no_q:
            userinfo, _, hostport = body_no_q.rpartition("@")
            creds = urllib.parse.unquote(userinfo) if ":" in userinfo else b64dec(userinfo)
        else:
            decoded = b64dec(body_no_q)
            creds, _, hostport = decoded.rpartition("@")
        method, sep, pw = creds.partition(":")
        hp = urllib.parse.urlsplit("//" + hostport)
        host, port = hp.hostname or "", int(hp.port or 0)
        if not sep or not method or not pw or not host or not (1 <= port <= 65535):
            raise ValueError("ss: некорректный формат")
        ob = {"type": "shadowsocks", "server": host, "server_port": port, "method": method, "password": pw}
        name = name or f"{host}:{port}"
        proto = "SS"

    else:
        u = urllib.parse.urlsplit(raw)
        host = u.hostname or ""
        port = int(u.port or 0)
        user = urllib.parse.unquote(u.username or "")
        qs = {k: v[0] for k, v in urllib.parse.parse_qs(u.query, keep_blank_values=True).items()}
        name = urllib.parse.unquote(u.fragment).strip() or f"{host}:{port}"
        if not host or not (1 <= port <= 65535) or not user:
            raise ValueError(f"{scheme}: некорректные host/port/user")

        if scheme == "vless":
            ob = {"type": "vless", "server": host, "server_port": port, "uuid": user, "packet_encoding": "xudp"}
            if qs.get("flow"):
                ob["flow"] = qs["flow"]
            ob.update(parse_tls_and_transport(qs, host, default_tls=False))
            proto = "VLESS"
        elif scheme == "trojan":
            ob = {"type": "trojan", "server": host, "server_port": port, "password": user}
            ob.update(parse_tls_and_transport(qs, host, default_tls=True))
            proto = "TROJAN"
        else:
            ob = {"type": "hysteria2", "server": host, "server_port": port, "password": user}
            tls = {"enabled": True}
            sni = qs.get("sni") or host
            if sni:
                tls["server_name"] = sni
            if str(qs.get("insecure") or qs.get("allowInsecure") or "").lower() in ("1", "true"):
                tls["insecure"] = True
            if qs.get("alpn"):
                items = [x.strip() for x in qs["alpn"].split(",") if x.strip()]
                if items:
                    tls["alpn"] = items
            ob["tls"] = tls
            if qs.get("obfs") == "salamander" and qs.get("obfs-password"):
                ob["obfs"] = {"type": "salamander", "password": qs["obfs-password"]}
            proto = "HY2"

    return {
        "id": node_id,
        "name": name,
        "proto": proto,
        "host": host,
        "port": port,
        "subId": sub_id,
        "ping": None,
        "outbound": ob,
    }


def sanitize_outbound(ob):
    if not isinstance(ob, dict) or ob.get("type") not in ALLOWED_OUTBOUND_TYPES:
        raise ValueError("неподдерживаемый тип outbound")
    clean = {k: v for k, v in ob.items() if k in ALLOWED_OUTBOUND_KEYS}
    host = clean.get("server")
    port = clean.get("server_port")
    if not isinstance(host, str) or not host.strip() or not isinstance(port, int) or not (1 <= port <= 65535):
        raise ValueError("некорректные server/server_port")
    clean["server"] = host.strip()
    return clean


def build_sb_config(outbound, mode="tun", ru_direct=True):
    inbounds = [
        {"type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1", "listen_port": 2080},
    ]
    if mode == "tun":
        inbounds.insert(0, {
            "type": "tun",
            "tag": "tun-in",
            "interface_name": "tun1",
            "address": ["172.19.0.1/30"],
            "mtu": 1400,
            "auto_route": True,
            "strict_route": False,
            "stack": "system",
        })
    rules = [
        {"action": "sniff"},
        {"protocol": "dns", "action": "hijack-dns"},
        {"ip_is_private": True, "outbound": "direct"},
    ]
    dns_rules = []
    if ru_direct:
        suffixes = [".ru", ".su", ".рф", "xn--p1ai"]
        rules.append({"domain_suffix": suffixes, "outbound": "direct"})
        dns_rules.append({"domain_suffix": suffixes, "server": "dns-direct"})
    return {
        "log": {"level": "info"},
        "dns": {
            "servers": [
                {"type": "https", "tag": "dns-remote", "server": "1.1.1.1", "detour": "proxy"},
                {"type": "udp", "tag": "dns-direct", "server": "77.88.8.8"},
            ],
            "rules": dns_rules,
            "final": "dns-remote",
        },
        "inbounds": inbounds,
        "outbounds": [
            dict(outbound, tag="proxy"),
            {"type": "direct", "tag": "direct"},
        ],
        "route": {
            "rules": rules,
            "final": "proxy",
            "auto_detect_interface": True,
            "default_domain_resolver": "dns-direct",
        },
    }


def check_sb_config(cfg):
    p = subprocess.run([SINGBOX, "check", "-c", "/dev/stdin"], input=json.dumps(cfg), text=True, capture_output=True)
    if p.returncode != 0:
        msg = (p.stderr or p.stdout).strip().splitlines()
        raise ValueError(msg[-1] if msg else "sing-box check failed")


def extract_uris(text):
    raw = text.strip()
    if "://" not in raw:
        try:
            raw = b64dec(raw)
        except (ValueError, UnicodeDecodeError):
            pass
    return [line.strip() for line in raw.splitlines() if URI_SCHEME_RE.match(line.strip())]


def fetch_sub(url):
    u = urllib.parse.urlsplit(url)
    if u.scheme not in ("http", "https") or not u.netloc:
        raise ValueError("некорректный URL подписки")
    req = urllib.request.Request(url, headers={"User-Agent": "Happ/4.8 sing-box/1.14"})
    with urllib.request.urlopen(req, timeout=8) as resp:
        title = resp.headers.get("profile-title", "").strip()
        if title.lower().startswith("base64:"):
            try:
                title = b64dec(title[7:]).strip()
            except (ValueError, UnicodeDecodeError):
                title = ""
        body = resp.read().decode("utf-8", errors="ignore")
    return title or u.netloc, body


def parse_xray_stream(ss, host):
    out = {}
    if not isinstance(ss, dict):
        return out
    sec = str(ss.get("security") or "none").lower()
    if sec in ("tls", "reality"):
        rs = ss.get("realitySettings") if sec == "reality" else ss.get("tlsSettings")
        rs = rs if isinstance(rs, dict) else {}
        tls = {"enabled": True}
        sni = rs.get("serverName") or host
        if sni:
            tls["server_name"] = sni
        if rs.get("allowInsecure") is True:
            tls["insecure"] = True
        alpn = rs.get("alpn")
        if isinstance(alpn, list) and alpn:
            tls["alpn"] = [str(x) for x in alpn if x]
        fp = rs.get("fingerprint") or ("chrome" if sec == "reality" else "")
        if fp:
            tls["utls"] = {"enabled": True, "fingerprint": str(fp)}
        if sec == "reality":
            pbk = str(rs.get("publicKey") or "")
            if not pbk:
                raise ValueError("reality: отсутствует publicKey")
            tls["reality"] = {
                "enabled": True,
                "public_key": pbk,
                "short_id": str(rs.get("shortId") or ""),
            }
        out["tls"] = tls

    net = str(ss.get("network") or "tcp").lower()
    if net == "grpc":
        gs = ss.get("grpcSettings") or {}
        out["transport"] = {"type": "grpc", "service_name": str(gs.get("serviceName") or "")}
    elif net == "ws":
        ws = ss.get("wsSettings") or {}
        tr = {"type": "ws", "path": str(ws.get("path") or "/")}
        headers = ws.get("headers")
        if isinstance(headers, dict) and headers.get("Host"):
            tr["headers"] = {"Host": str(headers["Host"])}
        out["transport"] = tr
    elif net == "httpupgrade":
        hs = ss.get("httpupgradeSettings") or {}
        tr = {"type": "httpupgrade", "path": str(hs.get("path") or "/")}
        if hs.get("host"):
            tr["host"] = str(hs["host"])
        out["transport"] = tr
    elif net in ("http", "h2"):
        hs = ss.get("httpSettings") or {}
        tr = {"type": "http", "path": str(hs.get("path") or "/")}
        if isinstance(hs.get("host"), list) and hs["host"]:
            tr["host"] = [str(x) for x in hs["host"] if x]
        out["transport"] = tr
    return out


def parse_xray_outbound(d, remarks="", sub_id=""):
    proto_raw = str(d.get("protocol") or "").lower()
    settings = d.get("settings") or {}
    ss = d.get("streamSettings") or {}
    tag = str(d.get("tag") or "")

    if proto_raw == "vless":
        vnext = (settings.get("vnext") or [{}])[0]
        user = (vnext.get("users") or [{}])[0]
        host = str(vnext.get("address") or "").strip()
        port = int(vnext.get("port") or 0)
        uid = str(user.get("id") or "").strip()
        if not host or not (1 <= port <= 65535) or not uid:
            raise ValueError("vless json: некорректные address/port/id")
        ob = {"type": "vless", "server": host, "server_port": port, "uuid": uid, "packet_encoding": "xudp"}
        if user.get("flow"):
            ob["flow"] = str(user["flow"])
        ob.update(parse_xray_stream(ss, host))
        proto = "VLESS"
    elif proto_raw == "vmess":
        vnext = (settings.get("vnext") or [{}])[0]
        user = (vnext.get("users") or [{}])[0]
        host = str(vnext.get("address") or "").strip()
        port = int(vnext.get("port") or 0)
        uid = str(user.get("id") or "").strip()
        if not host or not (1 <= port <= 65535) or not uid:
            raise ValueError("vmess json: некорректные address/port/id")
        ob = {
            "type": "vmess",
            "server": host,
            "server_port": port,
            "uuid": uid,
            "security": str(user.get("security") or "auto"),
            "alter_id": int(user.get("alterId") or 0),
        }
        ob.update(parse_xray_stream(ss, host))
        proto = "VMESS"
    elif proto_raw == "trojan":
        srv = (settings.get("servers") or [{}])[0]
        host = str(srv.get("address") or "").strip()
        port = int(srv.get("port") or 0)
        pw = str(srv.get("password") or "")
        if not host or not (1 <= port <= 65535) or not pw:
            raise ValueError("trojan json: некорректные address/port/password")
        ob = {"type": "trojan", "server": host, "server_port": port, "password": pw}
        ob.update(parse_xray_stream(ss, host))
        proto = "TROJAN"
    elif proto_raw == "shadowsocks":
        srv = (settings.get("servers") or [{}])[0]
        host = str(srv.get("address") or "").strip()
        port = int(srv.get("port") or 0)
        method = str(srv.get("method") or "")
        pw = str(srv.get("password") or "")
        if not host or not (1 <= port <= 65535) or not method or not pw:
            raise ValueError("shadowsocks json: некорректные параметры")
        ob = {"type": "shadowsocks", "server": host, "server_port": port, "method": method, "password": pw}
        proto = "SS"
    else:
        return None

    name = (remarks or (tag if tag not in ("proxy", "out", "") else "") or f"{host}:{port}").strip()
    nid = hashlib.sha256(json.dumps(ob, sort_keys=True).encode("utf-8")).hexdigest()[:12]
    return {"id": nid, "name": name, "proto": proto, "host": host, "port": port, "subId": sub_id, "ping": None, "outbound": ob}


def parse_json_nodes(text, sub_id=""):
    data = json.loads(text)
    items = data if isinstance(data, list) else [data]
    nodes = []
    last_err = ""
    for item in items:
        if not isinstance(item, dict):
            continue
        remarks = str(item.get("remarks") or item.get("tag") or "").strip()
        outbounds = item.get("outbounds") if isinstance(item.get("outbounds"), list) else [item]
        for ob_raw in outbounds:
            if not isinstance(ob_raw, dict):
                continue
            try:
                node = None
                if "protocol" in ob_raw:
                    node = parse_xray_outbound(ob_raw, remarks=remarks, sub_id=sub_id)
                elif ob_raw.get("type") in ALLOWED_OUTBOUND_TYPES:
                    ob = sanitize_outbound(ob_raw)
                    name = (str(ob_raw.get("tag") or "") if ob_raw.get("tag") not in ("proxy", "", None) else remarks) or f"{ob['server']}:{ob['server_port']}"
                    nid = hashlib.sha256(json.dumps(ob, sort_keys=True).encode("utf-8")).hexdigest()[:12]
                    proto = "SS" if ob["type"] == "shadowsocks" else ("HY2" if ob["type"] == "hysteria2" else ob["type"].upper())
                    node = {"id": nid, "name": name, "proto": proto, "host": ob["server"], "port": ob["server_port"], "subId": sub_id, "ping": None, "outbound": ob}
                if node:
                    check_sb_config(build_sb_config(node["outbound"], mode="proxy", ru_direct=True))
                    nodes.append(node)
            except (ValueError, TypeError, KeyError, IndexError) as e:
                last_err = str(e)
    return nodes, last_err


def parse_valid_nodes(text, sub_id=""):
    raw = text.strip()
    if raw.startswith("{") or raw.startswith("["):
        try:
            return parse_json_nodes(raw, sub_id=sub_id)
        except json.JSONDecodeError as e:
            return [], f"ошибка JSON: {e}"
    nodes = []
    last_err = ""
    for uri in extract_uris(text):
        try:
            node = parse_uri(uri, sub_id=sub_id)
            check_sb_config(build_sb_config(node["outbound"], mode="proxy", ru_direct=True))
            nodes.append(node)
        except (ValueError, TypeError, KeyError, json.JSONDecodeError) as e:
            last_err = str(e)
    return nodes, last_err


def upsert_nodes(data, new_nodes):
    by_id = {n["id"]: n for n in data["nodes"]}
    for n in new_nodes:
        prev = by_id.get(n["id"])
        if prev and prev.get("ping") is not None:
            n["ping"] = prev["ping"]
        by_id[n["id"]] = n
    data["nodes"] = list(by_id.values())


def cmd_vpn_add(b64_input):
    raw = b64dec(b64_input).strip()
    if not raw:
        sys.exit("пустой ввод")
    data = load_user_vpn()
    lines = [l.strip() for l in raw.splitlines() if l.strip()]

    if len(lines) == 1 and re.match(r"^https?://", lines[0], re.I):
        url = lines[0]
        sub_id = hashlib.sha256(url.encode("utf-8")).hexdigest()[:10]
        try:
            title, body = fetch_sub(url)
        except (OSError, ValueError) as e:
            sys.exit(f"не удалось загрузить подписку: {e}")
        nodes, last_err = parse_valid_nodes(body, sub_id=sub_id)
        if not nodes:
            sys.exit(f"в подписке нет рабочих ключей ({last_err or 'пустой ответ'})")
        data["nodes"] = [n for n in data["nodes"] if n.get("subId") != sub_id] + nodes
        sub_entry = {"id": sub_id, "name": title, "url": url, "count": len(nodes), "updated": datetime.now().strftime("%H:%M")}
        data["subs"] = [s for s in data["subs"] if s.get("id") != sub_id] + [sub_entry]
        if not data["selectedId"] or not any(n["id"] == data["selectedId"] for n in data["nodes"]):
            data["selectedId"] = nodes[0]["id"]
        save_user_vpn(data)
        print(f"Подписка «{title}»: добавлено {len(nodes)} серверов")
        return

    nodes, last_err = parse_valid_nodes(raw, sub_id="")
    if not nodes:
        sys.exit(f"не найдено валидных ключей ({last_err or 'проверьте формат ссылки'})")
    upsert_nodes(data, nodes)
    data["selectedId"] = nodes[0]["id"]
    save_user_vpn(data)
    print(f"Добавлено серверов: {len(nodes)}")


def cmd_vpn_sub_refresh(target_id=""):
    data = load_user_vpn()
    targets = [s for s in data["subs"] if not target_id or s.get("id") == target_id]
    if not targets:
        sys.exit("подписка не найдена")
    updated = 0
    errors = []
    for sub in targets:
        try:
            title, body = fetch_sub(sub["url"])
            nodes, last_err = parse_valid_nodes(body, sub_id=sub["id"])
            if not nodes:
                errors.append(f"{sub.get('name', sub['id'])}: {last_err or 'нет ключей'}")
                continue
            data["nodes"] = [n for n in data["nodes"] if n.get("subId") != sub["id"]] + nodes
            sub["name"] = title or sub.get("name") or sub["id"]
            sub["count"] = len(nodes)
            sub["updated"] = datetime.now().strftime("%H:%M")
            updated += 1
        except (OSError, ValueError) as e:
            errors.append(f"{sub.get('name', sub['id'])}: {e}")
    if updated == 0 and errors:
        sys.exit("; ".join(errors[:2]))
    if not any(n["id"] == data["selectedId"] for n in data["nodes"]):
        data["selectedId"] = data["nodes"][0]["id"] if data["nodes"] else ""
    save_user_vpn(data)
    print(f"Обновлено подписок: {updated}" + (f" (ошибки: {len(errors)})" if errors else ""))


def tcp_ping(node):
    try:
        infos = socket.getaddrinfo(node["host"], int(node["port"]), type=socket.SOCK_STREAM)
        if not infos:
            return -1
        af, socktype, proto, _, sa = infos[0]
        best = None
        for _ in range(2):
            try:
                t0 = time.monotonic()
                with socket.socket(af, socktype, proto) as s:
                    s.settimeout(1.2)
                    s.connect(sa)
                ms = int(round((time.monotonic() - t0) * 1000))
                if best is None or ms < best:
                    best = ms
            except OSError:
                continue
        return best if best is not None else -1
    except (OSError, ValueError):
        return -1


def cmd_vpn_ping():
    data = load_user_vpn()
    if not data["nodes"]:
        return
    with ThreadPoolExecutor(max_workers=16) as pool:
        results = list(pool.map(tcp_ping, data["nodes"]))
    for node, ms in zip(data["nodes"], results):
        node["ping"] = ms
    save_user_vpn(data)


def cmd_vpn_ip():
    for url in ("https://api.ipify.org", "https://icanhazip.com", "https://ifconfig.me/ip"):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "curl/8.0"})
            with urllib.request.urlopen(req, timeout=2.5) as resp:
                ip = resp.read().decode("utf-8", errors="ignore").strip()
            if ip and len(ip) <= 64 and "\n" not in ip and "<" not in ip:
                print(ip)
                return
        except (OSError, ValueError):
            continue
    sys.exit("не удалось определить внешний IP (таймаут)")


def cmd_sb_start(mode, ru_direct, b64_payload):
    require_root()
    if mode not in ("tun", "proxy") or ru_direct not in ("0", "1"):
        sys.exit("zapret-ctl: invalid sb-start options")
    try:
        payload = json.loads(b64dec(b64_payload))
        ob = sanitize_outbound(payload.get("outbound"))
        cfg = build_sb_config(ob, mode=mode, ru_direct=(ru_direct == "1"))
        check_sb_config(cfg)
    except (ValueError, TypeError, json.JSONDecodeError) as e:
        sys.exit(f"zapret-ctl: invalid node config: {e}")
    os.makedirs(SB_DIR, mode=0o755, exist_ok=True)
    os.chmod(SB_DIR, 0o755)
    write_atomic(SB_CONFIG, json.dumps(cfg), mode=0o600)
    write_atomic(SB_ACTIVE, json.dumps({
        "id": str(payload.get("id") or ""),
        "name": str(payload.get("name") or ob["server"]),
        "proto": str(payload.get("proto") or ob["type"].upper()),
        "mode": mode,
        "ruDirect": ru_direct == "1",
    }, ensure_ascii=False), mode=0o644)
    subprocess.run([SYSTEMCTL, "restart", SB_UNIT], check=True)


def cmd_status():
    base, state = zapret_base(), load_state()
    theme = {}
    try:
        with open(os.path.expanduser("~/.config/serpantinum/settings.json")) as f:
            theme = json.load(f).get("theme", {})
    except (OSError, ValueError):
        pass

    happd_state = run(SYSTEMCTL, "is-active", HAPP_UNIT)
    sb_state = run(SYSTEMCTL, "is-active", SB_UNIT)
    sb_running = {}
    try:
        with open(SB_ACTIVE, encoding="utf-8") as f:
            sb_running = json.load(f)
    except (OSError, ValueError):
        pass

    tuns = sorted(i for i in os.listdir("/sys/class/net") if i.startswith("tun"))
    if sb_state == "active" and "tun1" in tuns:
        tun_iface = "tun1"
    elif "tun0" in tuns:
        tun_iface = "tun0"
    else:
        tun_iface = tuns[0] if tuns else ""

    vpn_data = load_user_vpn()
    sub_names = {s.get("id", ""): s.get("name", "") for s in vpn_data["subs"]}
    ui_nodes = []
    for n in vpn_data["nodes"]:
        if not isinstance(n, dict) or "outbound" not in n:
            continue
        payload = b64enc(json.dumps({
            "id": n.get("id", ""),
            "name": n.get("name", ""),
            "proto": n.get("proto", ""),
            "outbound": n["outbound"],
        }, ensure_ascii=False))
        ui_nodes.append({
            "id": n.get("id", ""),
            "name": n.get("name", ""),
            "proto": n.get("proto", ""),
            "host": n.get("host", ""),
            "port": n.get("port", 0),
            "subId": n.get("subId", ""),
            "subName": sub_names.get(n.get("subId", ""), "Вручную"),
            "ping": n.get("ping"),
            "payload": payload,
        })
    ui_subs = [
        {
            "id": s.get("id", ""),
            "name": s.get("name", ""),
            "displayUrl": mask_url(s.get("url", "")),
            "count": s.get("count", 0),
            "updated": s.get("updated", "—"),
        }
        for s in vpn_data["subs"]
    ]

    print(json.dumps({
        "active": run(SYSTEMCTL, "is-active", UNIT),
        "autostart": not os.path.exists(NO_AUTOSTART),
        "happd": happd_state == "active",
        "happdState": happd_state,
        "sbActive": sb_state == "active",
        "sbState": sb_state,
        "sbAutostart": os.path.exists(SB_AUTOSTART),
        "sbRunning": sb_running,
        "vpn": {
            "mode": vpn_data["mode"],
            "ruDirect": vpn_data["ruDirect"],
            "selectedId": vpn_data["selectedId"],
            "nodes": ui_nodes,
            "subs": ui_subs,
        },
        "tun": tuns,
        "tunStats": {
            "iface": tun_iface,
            "rx": read_int(f"/sys/class/net/{tun_iface}/statistics/rx_bytes") if tun_iface else 0,
            "tx": read_int(f"/sys/class/net/{tun_iface}/statistics/tx_bytes") if tun_iface else 0,
        },
        "strategies": strategies(base),
        "state": state,
        "lists": {lst: read_list(base, lst) for lst in LISTS},
        "theme": theme,
    }))


def cmd_apply(strategy, game, ws, ipv6):
    require_root()
    if strategy not in strategies(zapret_base()) or game not in GAME_MODES or ws not in WS_MODES or ipv6 not in ("0", "1"):
        sys.exit("zapret-ctl: invalid apply arguments")
    write_atomic(STATE_FILE, json.dumps({"strategy": strategy, "gameFilter": game, "youtubeWs": ws, "ipv6": ipv6 == "1"}))
    # config itself is regenerated by ExecStartPre, so the old one is used for a clean ExecStop
    if run(SYSTEMCTL, "is-active", UNIT) == "active":
        subprocess.run([SYSTEMCTL, "restart", UNIT], check=True)


def cmd_save_lists(pairs):
    """pairs: NAME BASE64 [NAME BASE64 ...]; validate all first, then write, then restart once."""
    require_root()
    out = {}
    for name, b64 in zip(pairs[::2], pairs[1::2]):
        if name not in LISTS:
            sys.exit(f"zapret-ctl: unknown list {name}")
        lines = [l.strip() for l in base64.b64decode(b64).decode().splitlines()]
        bad = [l for l in lines if l and not l.startswith("#") and not LIST_LINE.match(l)]
        if bad:
            sys.exit(f"zapret-ctl: invalid entries in {name}: {', '.join(bad[:5])}")
        out[name] = "\n".join(l for l in lines if l) + "\n"
    for name, text in out.items():
        write_atomic(f"{STATE_DIR}/{name}", text)
    if run(SYSTEMCTL, "is-active", UNIT) == "active":
        subprocess.run([SYSTEMCTL, "restart", UNIT], check=True)


def main(argv):
    cmd, args = (argv[0], argv[1:]) if argv else ("", [])
    if cmd == "status":
        cmd_status()
    elif cmd == "logs":
        print(run(JOURNALCTL, "-u", UNIT, "-n", "200", "--no-pager", "-o", "short-iso"))
    elif cmd in ("start", "stop", "restart") and not args:
        require_root()
        subprocess.run([SYSTEMCTL, cmd, UNIT], check=True)
    elif cmd == "autostart" and args in (["on"], ["off"]):
        require_root()
        if args[0] == "off":
            open(NO_AUTOSTART, "w").close()
        elif os.path.exists(NO_AUTOSTART):
            os.remove(NO_AUTOSTART)
    elif cmd == "apply" and len(args) == 4:
        cmd_apply(*args)
    elif cmd == "save-lists" and args and len(args) % 2 == 0:
        cmd_save_lists(args)
    elif cmd == "sync-config":
        sync_config()
    elif cmd == "vpn-logs":
        unit = HAPP_UNIT if args == ["happ"] else SB_UNIT
        print(run(JOURNALCTL, "-u", unit, "-n", "200", "--no-pager", "-o", "short-iso"))
    elif cmd == "vpn-ip" and not args:
        cmd_vpn_ip()
    elif cmd == "vpn-add" and len(args) == 1:
        cmd_vpn_add(args[0])
    elif cmd == "vpn-del" and len(args) == 1:
        data = load_user_vpn()
        data["nodes"] = [n for n in data["nodes"] if n.get("id") != args[0]]
        if data["selectedId"] == args[0]:
            data["selectedId"] = data["nodes"][0]["id"] if data["nodes"] else ""
        save_user_vpn(data)
    elif cmd == "vpn-select" and len(args) == 1:
        data = load_user_vpn()
        if any(n.get("id") == args[0] for n in data["nodes"]):
            data["selectedId"] = args[0]
            save_user_vpn(data)
    elif cmd == "vpn-opts" and len(args) == 2 and args[0] in ("tun", "proxy") and args[1] in ("0", "1"):
        data = load_user_vpn()
        data["mode"] = args[0]
        data["ruDirect"] = args[1] == "1"
        save_user_vpn(data)
    elif cmd == "vpn-sub-refresh" and len(args) <= 1:
        cmd_vpn_sub_refresh(args[0] if args else "")
    elif cmd == "vpn-sub-del" and len(args) == 1:
        data = load_user_vpn()
        data["subs"] = [s for s in data["subs"] if s.get("id") != args[0]]
        data["nodes"] = [n for n in data["nodes"] if n.get("subId") != args[0]]
        if not any(n.get("id") == data["selectedId"] for n in data["nodes"]):
            data["selectedId"] = data["nodes"][0]["id"] if data["nodes"] else ""
        save_user_vpn(data)
    elif cmd == "vpn-ping" and not args:
        cmd_vpn_ping()
    elif cmd in ("vpn-start", "vpn-stop", "vpn-restart") and not args:
        require_root()
        subprocess.run([SYSTEMCTL, cmd[4:], HAPP_UNIT], check=True)
    elif cmd == "sb-start" and len(args) == 3:
        cmd_sb_start(*args)
    elif cmd in ("sb-stop", "sb-restart") and not args:
        require_root()
        subprocess.run([SYSTEMCTL, cmd[3:], SB_UNIT], check=True)
    elif cmd == "sb-autostart" and args in (["on"], ["off"]):
        require_root()
        os.makedirs(SB_DIR, mode=0o755, exist_ok=True)
        os.chmod(SB_DIR, 0o755)
        if args[0] == "on":
            open(SB_AUTOSTART, "w").close()
            os.chmod(SB_AUTOSTART, 0o644)
        elif os.path.exists(SB_AUTOSTART):
            os.remove(SB_AUTOSTART)
    else:
        sys.exit(
            "usage: zapret-ctl status|logs|start|stop|restart|autostart on|off|"
            "apply STRATEGY GAME WS IPV6|save-lists NAME BASE64 [...]|sync-config|"
            "vpn-logs [sb|happ]|vpn-ip|vpn-add B64|vpn-del ID|vpn-select ID|"
            "vpn-opts tun|proxy 0|1|vpn-sub-refresh [ID]|vpn-sub-del ID|vpn-ping|"
            "vpn-start|vpn-stop|vpn-restart|sb-start MODE RU_DIRECT B64|"
            "sb-stop|sb-restart|sb-autostart on|off"
        )


if __name__ == "__main__":
    main(sys.argv[1:])
