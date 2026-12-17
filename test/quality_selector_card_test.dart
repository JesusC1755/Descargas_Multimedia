import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_downloader/domain/models/media_info.dart';
import 'package:media_downloader/domain/models/stream_option.dart';
import 'package:media_downloader/presentation/widgets/quality_selector_card.dart';

const _fullHd =
    StreamOption(formatId: '1080', label: '1080p (Full HD)', extension: 'mp4', height: 1080, filesize: 42 << 20);
const _hd = StreamOption(
    formatId: '720', label: '720p (HD)', extension: 'mp4', height: 720, filesize: 14 << 20, filesizeIsApprox: true);
const _sd = StreamOption(formatId: '480', label: '480p (SD)', extension: 'mp4', height: 480);
const _m4a = StreamOption(
  formatId: 'm4a',
  label: 'Audio M4A',
  extension: 'm4a',
  note: 'Recomendado',
  filesize: 8 << 20,
  isAudioOnly: true,
);
const _mp3 = StreamOption(
  formatId: 'mp3',
  label: 'Audio MP3',
  extension: 'mp3',
  note: 'Compatible con cualquier reproductor',
  filesize: 10 << 20,
  isAudioOnly: true,
);
const _media = MediaInfo(
  url: 'https://example.com/video',
  title: 'Video de prueba',
  videoOptions: [_fullHd, _hd, _sd],
  audioOptions: [_m4a, _mp3],
);

void main() {
  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('Android organiza las resoluciones en dos columnas a $width dp', (tester) async {
      await _showSelector(tester, width: width);

      _expectTwoColumns(tester, _fullHd, _hd);
      final left = _optionRect(tester, _fullHd);
      final last = _optionRect(tester, _sd);
      expect(last.left, closeTo(left.left, 0.01));
      expect(last.width, closeTo(left.width, 0.01));
      expect(last.top, greaterThan(left.top));
      expect(find.text('~14 MB'), findsOneWidget);
      expect(find.text('Descargar Video · 42 MB'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Android conserva las columnas, los pesos y la selección de audio con texto ampliado', (tester) async {
    StreamOption? downloaded;
    await _showSelector(tester, width: 320, textScale: 2, onStartDownload: (option) => downloaded = option);
    _expectTwoColumns(tester, _fullHd, _hd);

    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    _expectTwoColumns(tester, _m4a, _mp3);
    expect(find.text('M4A'), findsOneWidget);
    expect(find.text('MP3'), findsOneWidget);
    expect(find.text('8.0 MB'), findsOneWidget);
    expect(find.text('Extraer Audio · 8.0 MB'), findsOneWidget);

    await tester.tap(find.byTooltip(_mp3.label));
    await tester.pumpAndSettle();
    final action = find.text('Extraer Audio · 10 MB');
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    expect(downloaded, same(_mp3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('las pestañas llenan el control y Recomendado cabe en una línea', (tester) async {
    await _showSelector(tester, width: 382);
    final videoTab = find.widgetWithText(InkWell, 'Video');
    final audioTab = find.widgetWithText(InkWell, 'Audio');
    final tabs = find.ancestor(of: audioTab, matching: find.byType(Row));
    final videoRect = tester.getRect(videoTab);
    final audioRect = tester.getRect(audioTab);
    final tabsRect = tester.getRect(tabs);
    expect(videoRect.width, closeTo(audioRect.width, 0.01));
    expect(videoRect.left, closeTo(tabsRect.left, 0.01));
    expect(audioRect.right, closeTo(tabsRect.right, 0.01));

    await tester.tap(audioTab);
    await tester.pumpAndSettle();
    final recommended = find.text('Recomendado');
    expect(tester.widget<Text>(recommended).maxLines, 1);
    expect(tester.renderObject<RenderParagraph>(recommended).didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('escritorio mantiene el ancho mínimo y la altura de sus tarjetas', (tester) async {
    await _showSelector(tester, width: 320, platform: TargetPlatform.linux);
    expect(_optionRect(tester, _fullHd).left, closeTo(_optionRect(tester, _hd).left, 0.01));
    expect(_optionRect(tester, _hd).top, greaterThan(_optionRect(tester, _fullHd).top));

    await _showSelector(tester, width: 680, platform: TargetPlatform.linux);
    _expectTwoColumns(tester, _fullHd, _hd);
    expect(_optionRect(tester, _fullHd).height, closeTo(40, 0.01));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _showSelector(
  WidgetTester tester, {
  required double width,
  TargetPlatform platform = TargetPlatform.android,
  double textScale = 1,
  ValueChanged<StreamOption>? onStartDownload,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 880);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(platform: platform),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: QualitySelectorCard(
          mediaInfo: _media,
          isDownloading: false,
          onStartDownload: onStartDownload ?? (_) {},
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Rect _optionRect(WidgetTester tester, StreamOption option) => tester.getRect(find.byTooltip(option.label));

void _expectTwoColumns(WidgetTester tester, StreamOption first, StreamOption second) {
  final left = _optionRect(tester, first);
  final right = _optionRect(tester, second);
  expect(right.left, greaterThan(left.right));
  expect(right.top, closeTo(left.top, 0.01));
  expect(right.width, closeTo(left.width, 0.01));
}
