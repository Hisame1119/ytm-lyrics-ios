import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/premium_stream_resolver.dart';

void main() {
  group('PremiumStreamResolver.buildDecipheredUrl', () {
    test('replaces n and appends sig', () {
      final url = PremiumStreamResolver.buildDecipheredUrl(
        baseUrl: 'https://example.com/videoplayback?n=old%20value&itag=774',
        sp: 'sig',
        sig: 'abc/def=',
        n: 'new value',
      );
      expect(
        url,
        'https://example.com/videoplayback?n=new+value&itag=774'
        '&sig=abc%2Fdef%3D',
      );
    });

    test('handles n as first parameter and custom sp', () {
      final url = PremiumStreamResolver.buildDecipheredUrl(
        baseUrl: 'https://example.com/videoplayback?itag=141&n=old',
        sp: 'signature',
        sig: 'xyz',
        n: 'pqr',
      );
      expect(
        url,
        'https://example.com/videoplayback?itag=141&n=pqr&signature=xyz',
      );
    });
  });
}
