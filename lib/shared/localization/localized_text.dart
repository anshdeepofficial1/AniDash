import 'package:flutter/material.dart' as material;

import 'app_localization_controller.dart';

/// Drop-in replacement for Flutter's Text that localizes registered interface
/// copy while leaving dynamic anime/manga metadata exactly as supplied.
class LocalizedText extends material.StatelessWidget {
  final String? data;
  final material.InlineSpan? textSpan;
  final material.TextStyle? style;
  final material.StrutStyle? strutStyle;
  final material.TextAlign? textAlign;
  final material.TextDirection? textDirection;
  final material.Locale? locale;
  final bool? softWrap;
  final material.TextOverflow? overflow;
  final material.TextScaler? textScaler;
  final int? maxLines;
  final String? semanticsLabel;
  final material.TextWidthBasis? textWidthBasis;
  final material.TextHeightBehavior? textHeightBehavior;
  final material.Color? selectionColor;

  const LocalizedText(
    String this.data, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : textSpan = null;

  const LocalizedText.rich(
    material.InlineSpan this.textSpan, {
    super.key,
    this.style,
    this.strutStyle,
    this.textAlign,
    this.textDirection,
    this.locale,
    this.softWrap,
    this.overflow,
    this.textScaler,
    this.maxLines,
    this.semanticsLabel,
    this.textWidthBasis,
    this.textHeightBehavior,
    this.selectionColor,
  }) : data = null;

  @override
  material.Widget build(material.BuildContext context) {
    if (textSpan != null) {
      final controller = AppLocalizationController.instance;
      return material.ListenableBuilder(
        listenable: controller,
        builder:
            (context, _) => material.Text.rich(
              _translateSpan(textSpan!, controller),
              style: style,
              strutStyle: strutStyle,
              textAlign: textAlign,
              textDirection: textDirection,
              locale: locale,
              softWrap: softWrap,
              overflow: overflow,
              textScaler: textScaler,
              maxLines: maxLines,
              semanticsLabel: semanticsLabel,
              textWidthBasis: textWidthBasis,
              textHeightBehavior: textHeightBehavior,
              selectionColor: selectionColor,
            ),
      );
    }
    final controller = AppLocalizationController.instance;
    return material.ListenableBuilder(
      listenable: controller,
      builder:
          (context, _) => material.Text(
            controller.translate(data!),
            style: style,
            strutStyle: strutStyle,
            textAlign: textAlign,
            textDirection: textDirection,
            locale: locale,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel:
                semanticsLabel == null
                    ? null
                    : controller.translate(semanticsLabel!),
            textWidthBasis: textWidthBasis,
            textHeightBehavior: textHeightBehavior,
            selectionColor: selectionColor,
          ),
    );
  }

  material.InlineSpan _translateSpan(
    material.InlineSpan span,
    AppLocalizationController controller,
  ) {
    if (span is! material.TextSpan) return span;
    return material.TextSpan(
      text: span.text == null ? null : controller.translate(span.text!),
      children: span.children
          ?.map((child) => _translateSpan(child, controller))
          .toList(growable: false),
      style: span.style,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel:
          span.semanticsLabel == null
              ? null
              : controller.translate(span.semanticsLabel!),
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }
}
