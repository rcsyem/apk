import 'dart:io';
import 'dart:typed_data';

/// Client-side network policy for Basit Search (spec §6).
///
/// Layer 1 is a strict host allowlist per connector. Layer 2 rejects IP
/// literals, userinfo, non-HTTPS schemes and unexpected ports. Layer 3 checks
/// the address the socket actually connected to (see [isPublicAddress]); it
/// is a defence-in-depth check, NOT a claim of full DNS-rebinding prevention:
/// the request is already on the wire when the peer address becomes known.
/// MVP safety rests on fixed Wikimedia hostnames + TLS certificate validation.
class NetworkPolicy {
  const NetworkPolicy(
    this.allowedHosts, {
    this.requireHttps = true,
    this.allowedPorts = const {443},
  });
  final Set<String> allowedHosts;

  /// Production always keeps true; only tests talking to a loopback fake set false.
  final bool requireHttps;
  final Set<int> allowedPorts;

  /// Returns null when [uri] may be requested, else a short reason (English,
  /// internal; never shown raw to users).
  String? check(Uri uri) {
    if (uri.scheme != 'https' && (requireHttps || uri.scheme != 'http')) {
      return 'scheme';
    }
    if (uri.userInfo.isNotEmpty) return 'userinfo';
    if (!allowedPorts.contains(uri.port)) return 'port';
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return 'host';
    if (isIpLiteral(host)) return 'ip-literal';
    if (!allowedHosts.contains(host)) return 'host-not-allowed';
    if (uri.hasFragment) return 'fragment';
    return null;
  }

  static bool isIpLiteral(String host) {
    var h = host;
    if (h.startsWith('[') && h.endsWith(']')) h = h.substring(1, h.length - 1);
    if (InternetAddress.tryParse(h) != null) return true;
    // Non-canonical IPv4 spellings that some resolvers accept (e.g. 2130706433,
    // 0x7f.1, 127.1). A real hostname label is never purely numeric/hex here.
    return RegExp(r'^(0x[0-9a-f]+|[0-9]+)(\.(0x[0-9a-f]+|[0-9]+)){0,3}$')
        .hasMatch(h);
  }

  /// True only for globally routable unicast addresses.
  static bool isPublicAddress(InternetAddress a) {
    final b = a.rawAddress;
    if (a.type == InternetAddressType.IPv4) return _publicV4(b);
    if (a.type == InternetAddressType.IPv6) return _publicV6(b);
    return false;
  }

  static bool _publicV4(Uint8List b) {
    if (b.length != 4) return false;
    final o0 = b[0], o1 = b[1], o2 = b[2];
    if (o0 == 0) return false; // 0.0.0.0/8 unspecified / "this network"
    if (o0 == 10) return false; // RFC1918
    if (o0 == 127) return false; // loopback
    if (o0 == 100 && (o1 & 0xC0) == 64) return false; // CGNAT 100.64/10
    if (o0 == 169 && o1 == 254) return false; // link-local
    if (o0 == 172 && (o1 & 0xF0) == 16) return false; // RFC1918 172.16/12
    if (o0 == 192 && o1 == 168) return false; // RFC1918
    if (o0 == 192 && o1 == 0 && o2 == 0) {
      return false; // IETF protocol assignments
    }
    if (o0 == 192 && o1 == 0 && o2 == 2) return false; // TEST-NET-1
    if (o0 == 192 && o1 == 88 && o2 == 99) {
      return false; // 6to4 relay anycast (deprecated)
    }
    if (o0 == 198 && (o1 & 0xFE) == 18) return false; // benchmarking 198.18/15
    if (o0 == 198 && o1 == 51 && o2 == 100) return false; // TEST-NET-2
    if (o0 == 203 && o1 == 0 && o2 == 113) return false; // TEST-NET-3
    if (o0 >= 224) return false; // multicast 224/4, reserved 240/4, broadcast
    return true;
  }

  static bool _publicV6(Uint8List b) {
    if (b.length != 16) return false;
    bool zero(int from, int to) {
      for (var i = from; i < to; i++) {
        if (b[i] != 0) return false;
      }
      return true;
    }

    if (zero(0, 16)) return false; // ::
    if (zero(0, 15) && b[15] == 1) return false; // ::1
    // IPv4-mapped ::ffff:a.b.c.d -> judge the embedded IPv4.
    if (zero(0, 10) && b[10] == 0xff && b[11] == 0xff) {
      return _publicV4(b.sublist(12));
    }
    // IPv4-compatible ::a.b.c.d (deprecated) -> embedded IPv4, never trusted.
    if (zero(0, 12)) return false;
    // NAT64 well-known prefix 64:ff9b::/96 -> embedded IPv4.
    if (b[0] == 0x00 &&
        b[1] == 0x64 &&
        b[2] == 0xff &&
        b[3] == 0x9b &&
        zero(4, 12)) {
      return _publicV4(b.sublist(12));
    }
    // Local-use NAT64 64:ff9b:1::/48.
    if (b[0] == 0x00 &&
        b[1] == 0x64 &&
        b[2] == 0xff &&
        b[3] == 0x9b &&
        b[4] == 0 &&
        b[5] == 1) {
      return false;
    }
    if (b[0] == 0x01 && b[1] == 0x00 && zero(2, 8)) {
      return false; // discard 100::/64
    }
    if ((b[0] & 0xFE) == 0xFC) return false; // unique-local fc00::/7
    if (b[0] == 0xFE && (b[1] & 0xC0) == 0x80) {
      return false; // link-local fe80::/10
    }
    if (b[0] == 0xFE && (b[1] & 0xC0) == 0xC0) {
      return false; // site-local fec0::/10
    }
    if (b[0] == 0xFF) return false; // multicast
    if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x0d && b[3] == 0xb8) {
      return false; // documentation
    }
    if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x00 && b[3] == 0x00) {
      return false; // Teredo 2001::/32
    }
    if (b[0] == 0x20 && b[1] == 0x02) {
      return false; // 6to4 2002::/16 (may embed private v4)
    }
    if (b[0] == 0x20 && b[1] == 0x01 && b[2] == 0x00 && (b[3] & 0xF0) == 0x10) {
      return false; // ORCHID
    }
    if ((b[0] & 0xE0) != 0x20) return false; // only 2000::/3 is global unicast
    return true;
  }
}
