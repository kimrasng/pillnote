import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

final _words = RegExp(r'\S+');
final _hangulBoundary = RegExp(r'([가-힣])(?=[가-힣])');

/// Keeps fitting Korean words together without changing stored or spoken text.
String koreanLineBreaks(
  String text, {
  required double maxWidth,
  required TextStyle style,
  required TextScaler textScaler,
  required TextDirection textDirection,
}) {
  final painter = TextPainter(
    textDirection: textDirection,
    textScaler: textScaler,
  );
  final result = text.replaceAllMapped(_words, (match) {
    final word = match.group(0)!;
    if (!_hangulBoundary.hasMatch(word)) return word;
    painter.text = TextSpan(text: word, style: style);
    painter.layout();
    if (painter.width > maxWidth) return word;
    return word.replaceAllMapped(
      _hangulBoundary,
      (syllable) => '${syllable.group(1)}\u2060',
    );
  });
  painter.dispose();
  return result;
}

class KoreanText extends Text {
  const KoreanText(
    super.data, {
    super.key,
    super.style,
    super.textAlign,
    super.maxLines,
    super.overflow,
  });

  @override
  Widget build(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    var effectiveStyle = style?.inherit == false
        ? style!
        : defaults.style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effectiveStyle = effectiveStyle.merge(
        const TextStyle(fontWeight: FontWeight.bold),
      );
    }
    return _KoreanRichText(
      text: TextSpan(
        text: data,
        style: effectiveStyle,
        semanticsLabel: data,
      ),
      textAlign: textAlign ?? defaults.textAlign ?? TextAlign.start,
      textScaler: MediaQuery.textScalerOf(context),
      softWrap: defaults.softWrap,
      maxLines: maxLines ?? defaults.maxLines,
      overflow: overflow ?? effectiveStyle.overflow ?? defaults.overflow,
      textWidthBasis: defaults.textWidthBasis,
      textHeightBehavior: defaults.textHeightBehavior,
    );
  }
}

class _KoreanRichText extends RichText {
  _KoreanRichText({
    required super.text,
    required super.textAlign,
    required super.textScaler,
    required super.softWrap,
    required super.maxLines,
    required super.overflow,
    required super.textWidthBasis,
    required super.textHeightBehavior,
  });

  @override
  RenderParagraph createRenderObject(BuildContext context) => _KoreanParagraph(
    text as TextSpan,
    textDirection: Directionality.of(context),
    textAlign: textAlign,
    textScaler: textScaler,
    softWrap: softWrap,
    maxLines: maxLines,
    overflow: overflow,
    locale: Localizations.maybeLocaleOf(context),
    textWidthBasis: textWidthBasis,
    textHeightBehavior: textHeightBehavior,
    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _KoreanParagraph renderObject,
  ) {
    renderObject.source = text as TextSpan;
    super.updateRenderObject(context, renderObject);
  }
}

class _KoreanParagraph extends RenderParagraph {
  _KoreanParagraph(
    this.source, {
    required super.textDirection,
    required super.textAlign,
    required super.textScaler,
    required super.softWrap,
    required super.maxLines,
    required super.overflow,
    required super.locale,
    required super.textWidthBasis,
    required super.textHeightBehavior,
    required super.devicePixelRatio,
  }) : super(source);

  TextSpan source;

  TextSpan _spanForWidth(double width) => TextSpan(
    text: koreanLineBreaks(
      source.text!,
      maxWidth: width,
      style: source.style!,
      textScaler: textScaler,
      textDirection: textDirection,
    ),
    style: source.style,
    semanticsLabel: source.text,
  );

  TextPainter _measure(double width) => TextPainter(
    text: _spanForWidth(width),
    textAlign: textAlign,
    textDirection: textDirection,
    textScaler: textScaler,
    maxLines: maxLines,
    ellipsis: overflow == TextOverflow.ellipsis ? '\u2026' : null,
    locale: locale,
    textWidthBasis: textWidthBasis,
    textHeightBehavior: textHeightBehavior,
  )..layout(
    maxWidth: softWrap || overflow == TextOverflow.ellipsis
        ? width
        : double.infinity,
  );

  @override
  double computeMaxIntrinsicHeight(double width) {
    final painter = _measure(width);
    final height = painter.height;
    painter.dispose();
    return height;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final painter = _measure(constraints.maxWidth);
    final result = constraints.constrain(painter.size);
    painter.dispose();
    return result;
  }

  @override
  void performLayout() {
    invokeLayoutCallback<BoxConstraints>((constraints) {
      text = _spanForWidth(constraints.maxWidth);
    });
    super.performLayout();
  }
}
