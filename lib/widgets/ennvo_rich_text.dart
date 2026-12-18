import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../theme/ennvo_theme.dart';
import '../utils/discovery_logic.dart';

/// Renders body/caption text with clickable blue `#hashtags` and `@mentions`.
class EnnvoRichText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color? accentColor;
  final int? maxLines;
  final TextOverflow overflow;
  final TextAlign textAlign;
  final ValueChanged<String>? onHashtagTap;
  final ValueChanged<String>? onMentionTap;
  final String? suffixText;
  final TextStyle? suffixStyle;
  final VoidCallback? onSuffixTap;

  const EnnvoRichText({
    super.key,
    required this.text,
    required this.style,
    this.accentColor,
    this.maxLines,
    this.overflow = TextOverflow.clip,
    this.textAlign = TextAlign.start,
    this.onHashtagTap,
    this.onMentionTap,
    this.suffixText,
    this.suffixStyle,
    this.onSuffixTap,
  });

  @override
  State<EnnvoRichText> createState() => _EnnvoRichTextState();
}

class _EnnvoRichTextState extends State<EnnvoRichText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final tokens = splitRichTextTokens(widget.text);
    final highlight = widget.accentColor ?? EnnvoColors.primaryBlue;

    final children = <InlineSpan>[
      for (final tok in tokens)
        if (tok.isHashtag || tok.isMention)
          () {
            TapGestureRecognizer? recognizer;
            if (tok.isHashtag && widget.onHashtagTap != null) {
              recognizer = TapGestureRecognizer()
                ..onTap = () => widget.onHashtagTap!(tok.text);
              _recognizers.add(recognizer);
            } else if (tok.isMention && widget.onMentionTap != null) {
              recognizer = TapGestureRecognizer()
                ..onTap = () => widget.onMentionTap!(tok.text);
              _recognizers.add(recognizer);
            }
            return TextSpan(
              text: tok.text,
              recognizer: recognizer,
              style: widget.style.copyWith(
                color: highlight,
                fontWeight: FontWeight.w600,
              ),
            );
          }()
        else
          TextSpan(text: tok.text),
    ];

    if (widget.suffixText != null && widget.suffixText!.isNotEmpty) {
      TapGestureRecognizer? suffixRec;
      if (widget.onSuffixTap != null) {
        suffixRec = TapGestureRecognizer()..onTap = widget.onSuffixTap;
        _recognizers.add(suffixRec);
      }
      children.add(
        TextSpan(
          text: widget.suffixText,
          recognizer: suffixRec,
          style: widget.suffixStyle ?? widget.style,
        ),
      );
    }

    return Text.rich(
      TextSpan(
        style: widget.style,
        children: children,
      ),
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      textAlign: widget.textAlign,
    );
  }
}
