import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songnest_mobile/core/theme/songnest_theme.dart';
import 'package:songnest_mobile/features/widgets/widget_models.dart';
import 'package:songnest_mobile/shared/widgets/playful_motion.dart';

void main() {
  test('all SongnestPalettes produce distinct light and dark themes', () {
    final primaries = <Color>{};
    for (final p in SongnestPalette.values) {
      final dark = SongnestColors.forPalette(p, Brightness.dark);
      final light = SongnestColors.forPalette(p, Brightness.light);
      expect(dark.background, isNot(equals(light.background)));
      primaries.add(dark.primary);
    }
    expect(primaries.length, SongnestPalette.values.length);
  });

  test('Spotify Dark is the default palette with authentic #000000 / #141414 / #1ED760 tokens', () {
    expect(SongnestPalette.fromStorage(null), SongnestPalette.noir);
    final spotify = SongnestColors.forPalette(
      SongnestPalette.noir,
      Brightness.dark,
      dynamicPrimary: const Color(0xFF2E5266),
    );
    expect(spotify.background, equals(const Color(0xFF000000)));
    expect(spotify.card, equals(const Color(0xFF141414)));
    expect(spotify.muted, equals(const Color(0xFF1F1F1F)));
    expect(spotify.primary, equals(const Color(0xFF1ED760)));
    expect(spotify.artworkTint, isNotNull);

    final cfg = HomeWidgetConfig.fromJson(
      const HomeWidgetConfig(theme: HomeWidgetTheme.noir).toJson(),
    );
    expect(cfg.theme, HomeWidgetTheme.noir);
  });

  test('dynamic artwork accent adjusts primary with readable contrast', () {
    final c = SongnestColors.forPalette(
      SongnestPalette.sunsetCoral,
      Brightness.dark,
      dynamicPrimary: const Color(0xFF0A0A80),
      dynamicAccent: const Color(0xFF109030),
    );
    expect(c.primary, isNot(equals(const Color(0xFFFF6B4A))));
    expect(HSLColor.fromColor(c.primary).lightness, greaterThanOrEqualTo(0.55));
  });

  test('amoledMode produces true #000000 background across all palettes', () {
    for (final p in SongnestPalette.values) {
      final amoled = SongnestColors.forPalette(
        p,
        Brightness.dark,
        amoledMode: true,
      );
      expect(amoled.background, equals(const Color(0xFF000000)));
      expect(amoled.card, equals(const Color(0xFF09090C)));
    }
  });

  testWidgets('BouncyTap triggers onTap and VinylBuddy paints cleanly',
      (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: SongnestTheme.dark(palette: SongnestPalette.berryPop),
        home: Scaffold(
          body: Column(
            children: [
              const VinylBuddy(mood: VinylBuddyMood.happy, size: 72),
              BouncyTap(
                onTap: () => tapped = true,
                child: const Text('Press me'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Press me'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tapped, isTrue);
  });
}
