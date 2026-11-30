import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:portable_ai_flutter/design/design.dart';
import 'package:portable_ai_flutter/models/ai_model_info.dart';
import 'package:portable_ai_flutter/theme/app_theme.dart';

void main() {
  tearDown(() {
    Get.reset();
  });

  test('LiquidPillPhysics settles cleanly at target tab and stays in bounds', () {
    final physics = LiquidPillPhysics(count: 3, index: 0);
    expect(physics.pos, 0);

    physics.tapTo(2);
    expect(physics.held, isTrue);

    for (var i = 0; i < 72; i++) {
      physics.step(1 / 60, pxPerTab: 120);
      expect(physics.pos, greaterThanOrEqualTo(-0.2));
      expect(physics.pos, lessThanOrEqualTo(2.4));
    }

    expect(physics.settled, isTrue);
    expect(physics.nearestIndex, 2);
    expect((physics.pos - 2.0).abs(), lessThan(0.01));
  });

  testWidgets('GlassSurface builds across all three quality tiers', (
    tester,
  ) async {
    final ctrl = Get.put(GlassController());

    for (final tier in GlassQuality.values) {
      ctrl.quality.value = tier;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Center(
              child: GlassSurface(
                padding: EdgeInsets.all(16),
                child: Text('Glass Test'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Glass Test'), findsOneWidget);
    }
  });

  testWidgets('IosSwitch toggles state and invokes onChanged', (tester) async {
    var value = false;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Center(
              child: IosSwitch(
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ),
        ),
      ),
    );

    expect(value, isFalse);
    await tester.tap(find.byType(IosSwitch));
    await tester.pumpAndSettle();
    expect(value, isTrue);
  });

  testWidgets('UnDevMark renders cleanly in framed and unframed modes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkTheme,
        home: const Scaffold(
          body: Row(
            children: [
              UnDevMark(size: 64, framed: true),
              UnDevMark(size: 48, framed: false),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(UnDevMark), findsNWidgets(2));
  });

  test('Smart v2 catalog parses curated LLMs and diffusion checkpoints cleanly', () {
    final raw = File('assets/models_catalog.json').readAsStringSync();
    final list = (jsonDecode(raw) as List)
        .map((e) => AiModelInfo.fromJson(e as Map<String, dynamic>))
        .toList();

    final llms = list.where((m) => m.isLlm).toList();
    final images = list.where((m) => m.isImage).toList();
    expect(llms.length, greaterThanOrEqualTo(10));
    expect(images.length, greaterThanOrEqualTo(5));

    for (final m in list) {
      final lower = m.filename.toLowerCase();
      expect(
        lower.endsWith('.gguf') ||
            lower.endsWith('.safetensors') ||
            lower.endsWith('.ckpt'),
        isTrue,
        reason: 'Unexpected container extension for ${m.id}',
      );
      expect(m.url.startsWith('https://huggingface.co/'), isTrue);
      expect(m.sizeGb, greaterThan(0.0));
      expect(m.resolvedDownloadBytes, greaterThan(0));
      expect(m.sha256, isNotNull);
      expect(m.sha256!.length, 64);
      expect(m.license.isNotEmpty, isTrue);
    }
  });
}
