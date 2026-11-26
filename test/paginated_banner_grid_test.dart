import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:setgo/src/data/models/banner_model.dart';
import 'package:setgo/src/data/providers/screen_size_provider.dart';
import 'package:setgo/src/interfaces/components/common/paginated_banner_grid.dart';
import 'package:setgo/src/interfaces/components/home/banner_section.dart';
import 'package:setgo/src/interfaces/components/home/video_banner_player.dart';

void main() {
  testWidgets(
    'buildPaginatedGridSliversWithBanners unmutes video banners by default',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const videoBanner = BannerModel(
        id: 'b1',
        mediaType: 'video',
        videoUrl: 'https://example.com/banner.mp4',
        videoMuted: true,
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: ScreenSizeScope(
              child: Consumer(
                builder: (context, ref, _) {
                  final screenSize = ref.watch(screenSizeProvider);
                  return Scaffold(
                    body: CustomScrollView(
                      slivers: buildPaginatedGridSliversWithBanners<int>(
                        items: [1, 2],
                        itemBuilder: (_, _, i) => Text('Item $i'),
                        banners: const [videoBanner],
                        hasMore: false,
                        screenSize: screenSize,
                        childAspectRatio: 1.0,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.pump();

      final bannerSection = tester.widget<BannerSection>(
        find.byType(BannerSection),
      );
      expect(bannerSection.forceUnmute, isTrue);

      final videoPlayer = tester.widget<VideoBannerPlayer>(
        find.byType(VideoBannerPlayer),
      );
      expect(videoPlayer.muted, isFalse);

      // Unmount and flush VisibilityDetector's 500ms timer before teardown.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 600));
    },
  );
}
