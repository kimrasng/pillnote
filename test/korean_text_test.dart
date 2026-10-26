import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/widgets/common/korean_text.dart';

void main() {
  testWidgets('fitting Korean words wrap together and retain their semantics', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    const text = '가나다 라마바';
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 110,
            child: KoreanText(text, style: TextStyle(fontSize: 20)),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(KoreanText),
    );
    final laidOut = paragraph.text.toPlainText(includeSemanticsLabels: false);
    expect(laidOut.replaceAll('\u2060', ''), text);
    Rect box(String syllable) => paragraph
        .getBoxesForSelection(
          TextSelection(
            baseOffset: laidOut.indexOf(syllable),
            extentOffset: laidOut.indexOf(syllable) + 1,
          ),
        )
        .single
        .toRect();
    expect(box('라').top, box('바').top);
    expect(box('라').top, greaterThan(box('가').top));
    expect(tester.widget<KoreanText>(find.byType(KoreanText)).data, text);
    expect(find.bySemanticsLabel(text), findsOneWidget);
    semantics.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets('oversized Korean words can still wrap on narrow screens', (
    tester,
  ) async {
    const text = '가나다라마바사아자차카타파하';
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 60,
            child: KoreanText(text, style: TextStyle(fontSize: 20)),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(KoreanText),
    );
    expect(paragraph.text.toPlainText(), text);
    expect(paragraph.size.width, 60);
    expect(
      paragraph
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: text.length),
          )
          .length,
      greaterThan(1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Korean paragraphs support intrinsic and sliver-fill layouts', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: SizedBox(
                  width: 110,
                  child: IntrinsicHeight(
                    child: KoreanText(
                      '가나다 라마바',
                      style: TextStyle(fontSize: 20),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(KoreanText)).height, greaterThan(20));
  });
}
