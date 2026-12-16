import 'package:flutter/widgets.dart';

class AboutVersionBannerText extends StatelessWidget {
  const AboutVersionBannerText({
    super.key,
    required this.text,
    required this.targetLabel,
    required this.style,
    this.textAlign = TextAlign.center,
  });

  static const List<String> _productNames = <String>['摩多', 'Moduo'];

  final String text;
  final String targetLabel;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final label = targetLabel.trim();
    final productName = _productNames.firstWhere(
      text.startsWith,
      orElse: () => '',
    );
    if (label.isEmpty || productName.isEmpty) {
      return Text(
        text,
        style: style,
        textAlign: textAlign,
      );
    }

    final defaultFontSize = DefaultTextStyle.of(context).style.fontSize ?? 24;
    final baseFontSize = style.fontSize ?? defaultFontSize;
    final versionText = _extractVersionText(text, productName);
    final detailText =
        ['for $label', if (versionText.isNotEmpty) versionText].join(' ');

    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: productName),
          TextSpan(
            text: '\n$detailText',
            style: style.copyWith(
              fontSize: baseFontSize * 0.58,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      textAlign: TextAlign.start,
    );
  }

  String _extractVersionText(String bannerText, String productName) {
    final tail = bannerText.substring(productName.length).trim();
    if (tail.isEmpty) {
      return '';
    }
    final match = RegExp(r'[:：]\s*(.+)$').firstMatch(tail);
    return (match?.group(1) ?? tail).trim();
  }
}
