import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:piggywalletspinearn/PSTool/ps_fortune_offer_dialog.dart';

import 'fixtures/fortune_ad_images.dart';

const _landscapeArtwork =
    'iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAIAAAA7ljmRAAAALElEQVR4nA3HQQEAMAwCscrBUB0g4t5VggMsbvllJFacqBiZNWfqn7DhQsMDCrIPWzgpYscAAAAASUVORK5CYII=';
const _portraitArtwork =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAADCAIAAAA2iEnWAAAAHElEQVR4nGPQ0KgI1ahg0EipCE0BUgsqQhdUAAA85wagrJf/vQAAAABJRU5ErkJggg==';

void main() {
  testWidgets(
    'full artwork keeps its aspect ratio within the screen and safe area',
    (tester) async {
      const insets = FakeViewPadding(top: 24, bottom: 48, left: 12, right: 16);
      tester.view.devicePixelRatio = 1;
      tester.view.viewPadding = insets;
      tester.view.padding = insets;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewPadding);
      addTearDown(tester.view.resetPadding);

      for (final (size, source, expectedArtwork) in [
        (const Size(320, 480), _landscapeArtwork, const Size(260, 195)),
        (const Size(320, 480), _portraitArtwork, const Size(240, 360)),
        (const Size(390, 844), _portraitArtwork, const Size(330, 495)),
        (const Size(568, 320), _landscapeArtwork, const Size(928 / 3, 232)),
      ]) {
        tester.view.physicalSize = size;
        final offer = await _mountOffer(tester, artwork: source);
        await offer.open();
        await tester.pump(const Duration(seconds: 5));
        final image = find.byType(Image);
        final artwork = tester.getRect(image);
        final safeArea = Rect.fromLTRB(
          insets.left,
          insets.top,
          size.width - insets.right,
          size.height - insets.bottom,
        );
        final closeButton = find.byType(CloseButton);
        final close = tester.getRect(closeButton);
        final closeSurface = find.descendant(
          of: closeButton,
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.color == Colors.black54,
          ),
        );

        expect(artwork.height, closeTo(expectedArtwork.height, 0.001));
        expect(artwork.width, closeTo(expectedArtwork.width, 0.001));
        expect((artwork.center - safeArea.center).distance, lessThan(0.001));
        expect(tester.getSize(closeSurface), const Size.square(22));
        expect(close.top - artwork.top, closeTo(8, 0.001));
        expect(artwork.right - close.right, closeTo(8, 0.001));
        for (final rect in [artwork, close]) {
          final safeBounds = safeArea.inflate(0.01);
          expect(
            safeBounds.contains(rect.topLeft) &&
                safeBounds.contains(rect.bottomRight),
            isTrue,
          );
        }
        final widget = tester.widget<Image>(image);
        expect(widget.fit, BoxFit.contain);
        expect(widget.alignment, Alignment.center);
        expect((widget.image as MemoryImage).bytes, same(offer.bytes));

        await tester.tapAt(Offset(artwork.left + 2, artwork.bottom - 2));
        await tester.pumpAndSettle();
        expect(offer.result, isTrue);
      }
    },
  );

  testWidgets('close, outside taps and back all dismiss without accepting', (
    tester,
  ) async {
    final offer = await _mountOffer(tester);

    await offer.open();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(offer.result, isFalse);

    await offer.open();
    final artwork = tester.getRect(find.byType(Image));
    await tester.tapAt(Offset(artwork.center.dx, artwork.bottom + 2));
    await tester.pumpAndSettle();
    expect(offer.result, isFalse);

    await offer.open();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(offer.result, isFalse);
  });

  testWidgets(
    'close appears after five seconds with the artwork still showing',
    (tester) async {
      final offer = await _mountOffer(tester);
      final close = find.byTooltip('Close');
      await offer.open(settle: false);
      for (var remaining = 5; remaining >= 1; remaining--) {
        expect(find.text('${remaining}s'), findsOneWidget);
        expect(close, findsNothing);
        if (remaining > 1) await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump(const Duration(milliseconds: 999));
      expect(close, findsNothing);

      await tester.pump(const Duration(milliseconds: 1));
      expect(close, findsOneWidget);
      expect(find.text('1s'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(offer.result, isNull);
      expect(find.byType(Image), findsOneWidget);

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(offer.result, isFalse);
      expect(find.byType(Image), findsNothing);
    },
  );

  testWidgets(
    'a new offer starts at five seconds and accepts taps immediately',
    (tester) async {
      final offer = await _mountOffer(tester);
      await offer.open();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('4s'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(offer.result, isFalse);

      await offer.open();
      final countdown = find.text('5s');
      expect(countdown, findsOneWidget);
      await tester.tapAt(tester.getCenter(countdown));
      await tester.pumpAndSettle();
      expect(offer.result, isTrue);
      expect(find.text('Open offer'), findsOneWidget);
    },
  );
}

Future<_OfferTest> _mountOffer(
  WidgetTester tester, {
  String artwork = fortunePngBase64,
}) async {
  final offer = _OfferTest(tester, base64Decode(artwork));
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              offer.result = await showPSFortuneOfferDialog(
                context,
                imageBytes: offer.bytes,
                title: 'Offer partner',
              );
            },
            child: const Text('Open offer'),
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(
    () => precacheImage(
      MemoryImage(offer.bytes),
      tester.element(find.text('Open offer')),
    ),
  );
  return offer;
}

class _OfferTest {
  _OfferTest(this.tester, this.bytes);

  final WidgetTester tester;
  final Uint8List bytes;
  bool? result;

  Future<void> open({bool settle = true}) async {
    result = null;
    await tester.tap(find.text('Open offer'));
    await tester.pump();
    if (settle) await tester.pumpAndSettle();
  }
}
