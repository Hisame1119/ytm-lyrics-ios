import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/ytm/presentation/widgets/ytm_artwork.dart';

void main() {
  testWidgets(
    'animating display size keeps the same image cache key (no re-decode flicker)',
    (tester) async {
      const url = 'https://lh3.googleusercontent.com/abc=w120-h120-l90-rj';

      Future<ImageProvider> providerAt(double size) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: YtmArtwork(artworkUrl: url, size: size, networkSize: 544),
            ),
          ),
        );
        return tester.widget<Image>(find.byType(Image)).image;
      }

      final small = await providerAt(48);
      final mid = await providerAt(173.5);
      final large = await providerAt(342.25);
      expect(mid, equals(small));
      expect(large, equals(small));
    },
  );
}
