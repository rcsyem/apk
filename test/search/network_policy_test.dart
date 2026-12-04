import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/network_policy.dart';

void main() {
  const policy = NetworkPolicy({'ar.wikipedia.org'});

  group('NetworkPolicy.check', () {
    test('allows only HTTPS to an allowlisted host on 443', () {
      expect(policy.check(Uri.parse('https://ar.wikipedia.org/w/api.php?a=1')),
          isNull);
      expect(
          policy.check(Uri.parse('https://AR.Wikipedia.org/wiki/x')), isNull);
      expect(policy.check(Uri.parse('http://ar.wikipedia.org/')), 'scheme');
      expect(policy.check(Uri.parse('ftp://ar.wikipedia.org/')), 'scheme');
      expect(policy.check(Uri.parse('https://en.wikipedia.org/')),
          'host-not-allowed');
      expect(policy.check(Uri.parse('https://ar.wikipedia.org.evil.com/')),
          'host-not-allowed');
      expect(policy.check(Uri.parse('https://ar.wikipedia.org:8443/')), 'port');
      expect(
          policy.check(Uri.parse('https://u:p@ar.wikipedia.org/')), 'userinfo');
    });

    test('rejects IP literals in every spelling', () {
      for (final u in [
        'https://127.0.0.1/',
        'https://10.0.0.1/',
        'https://[::1]/',
        'https://[fe80::1]/',
        'https://2130706433/',
        'https://0x7f.1/',
        'https://127.1/',
      ]) {
        expect(policy.check(Uri.parse(u)), isNotNull, reason: u);
      }
      expect(NetworkPolicy.isIpLiteral('192.168.1.1'), isTrue);
      expect(NetworkPolicy.isIpLiteral('[2001:db8::1]'), isTrue);
      expect(NetworkPolicy.isIpLiteral('ar.wikipedia.org'), isFalse);
    });
  });

  group('NetworkPolicy.isPublicAddress', () {
    bool pub(String a) => NetworkPolicy.isPublicAddress(InternetAddress(a));

    test('rejects non-public IPv4 ranges', () {
      for (final a in [
        '0.0.0.0',
        '10.1.2.3',
        '127.0.0.1',
        '100.64.0.1',
        '100.127.255.254',
        '169.254.1.1',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.0.1',
        '192.0.0.8',
        '192.0.2.1',
        '198.18.0.1',
        '198.19.255.1',
        '198.51.100.1',
        '203.0.113.9',
        '224.0.0.1',
        '239.1.1.1',
        '240.0.0.1',
        '255.255.255.255',
      ]) {
        expect(pub(a), isFalse, reason: a);
      }
    });

    test('accepts public IPv4, including neighbours of private ranges', () {
      for (final a in [
        '185.15.59.224',
        '8.8.8.8',
        '100.128.0.1',
        '172.32.0.1',
        '11.0.0.1',
        '100.63.255.255'
      ]) {
        expect(pub(a), isTrue, reason: a);
      }
    });

    test('rejects non-public IPv6 and judges embedded IPv4', () {
      for (final a in [
        '::',
        '::1',
        'fc00::1',
        'fd12:3456::1',
        'fe80::1',
        'fec0::1',
        'ff02::1',
        '2001:db8::1',
        '::ffff:127.0.0.1',
        '::ffff:10.0.0.1',
        '::127.0.0.1',
        '64:ff9b::a00:1',
        '2002:c0a8:101::1',
        '2001:0:4136:e378::1',
        '100::1',
      ]) {
        expect(pub(a), isFalse, reason: a);
      }
      expect(pub('2620:0:862:ed1a::1'), isTrue); // Wikimedia
      expect(pub('::ffff:185.15.59.224'), isTrue);
      expect(pub('64:ff9b::808:808'), isTrue);
    });
  });
}
