import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:highlight/highlight.dart' as hl;
import 'package:markdown/markdown.dart' as md;

class RichMessage extends StatelessWidget {
  const RichMessage(this.raw, {super.key, required this.style});
  final String raw;
  final TextStyle style;

  static final _format =
      RegExp(r'[`*$#|>_~]|\\+[([]|(?:^|\n)\s*(?:[-+] |\d+\. )');
  static final _fences = RegExp(
      r'^ {0,3}(`{3,}|~{3,})([^\n]*)\n([\s\S]*?)^ {0,3}\1[~`]*[ \t]*$',
      multiLine: true);

  static List<String> codeBlocks(String text) => _fences
      .allMatches(text)
      .map((m) => m[3]!.replaceFirst(RegExp(r'\n$'), ''))
      .toList();

  static String? formulaSource(String text) {
    // Search outside fenced code and inline code, where delimiters are literal.
    final prose =
        text.replaceAll(_fences, '').replaceAll(RegExp(r'`[^`\n]+`'), '');
    final matches = _MathSyntax.delimiters
        .allMatches(prose)
        .where((m) => _MathSyntax.isFormula(m))
        .map((m) => m[0]!)
        .toList();
    return matches.isEmpty ? null : matches.join('\n');
  }

  static final _standaloneMath = RegExp(
    r'^ {0,3}(?:\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\])[ \t]*$',
    multiLine: true,
  );

  // A second slash sometimes survives model/transport escaping. Normalize only
  // paired delimiters in prose and preserve existing TeX escapes inside.
  static String _renderableProse(String prose) =>
      prose.replaceAllMapped(RegExp(r'(?<!\\)\\\\([\[(])([\s\S]+?)\\\\([\])])'),
          (m) {
        final open = m[1]!;
        final close = m[3]!;
        if ((open == '(' && close != ')') || (open == '[' && close != ']')) {
          return m[0]!;
        }
        return '\\$open${m[2]}\\$close';
      });

  static final _plainEquation = RegExp(
      r'^[ \t]*((?:Cov|Var|E)[(\[][A-Za-z0-9, +\-²³]+[)\]] *=[A-Za-z0-9 \t,()\[\].^²³+×*/−\-]+)[ \t]*$',
      multiLine: true);

  void _addProse(List<Widget> widgets, String text) {
    final prose = _renderableProse(text).replaceAllMapped(_plainEquation, (m) {
      final equation = m[1]!
          .replaceAll('²', '^{2}')
          .replaceAll('³', '^{3}')
          .replaceAll('×', r'\times ')
          .replaceAll('−', '-')
          .replaceAll('Cov', r'\operatorname{Cov}')
          .replaceAll('Var', r'\operatorname{Var}');
      return '\$\$$equation\$\$';
    });
    var start = 0;
    for (final match in _standaloneMath.allMatches(prose)) {
      if (match.start > start) {
        widgets.add(_markdown(prose.substring(start, match.start)));
      }
      final source = (match[1] ?? match[2])!.trim();
      widgets.add(source.length > 1200
          ? Text(match[0]!, style: style)
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: _formula(source, style, display: true),
            ));
      start = match.end;
    }
    if (start < prose.length) widgets.add(_markdown(prose.substring(start)));
  }

  @override
  Widget build(BuildContext context) {
    if (raw.length > 10000 ||
        (!_format.hasMatch(raw) && !_plainEquation.hasMatch(raw))) {
      return Text(raw, style: style);
    }
    try {
      final widgets = <Widget>[];
      var start = 0;
      for (final fence in _fences.allMatches(raw)) {
        if (fence.start > start) {
          _addProse(widgets, raw.substring(start, fence.start));
        }
        widgets.add(CodePanel(
            code: fence[3]!.replaceFirst(RegExp(r'\n$'), ''),
            language: fence[2]!.trim()));
        start = fence.end;
      }
      if (start < raw.length) _addProse(widgets, raw.substring(start));
      return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: widgets);
    } catch (_) {
      return Text(raw, style: style);
    }
  }

  Widget _markdown(String data) => MarkdownBody(
        data: data, softLineBreak: true,
        extensionSet: md.ExtensionSet.gitHubFlavored,
        inlineSyntaxes: [_MathSyntax()],
        builders: {
          'tex': _MathBuilder(false, style),
          'displaytex': _MathBuilder(true, style)
        },
        styleSheet: MarkdownStyleSheet(
          p: style,
          h1: style.copyWith(fontSize: 21, fontWeight: FontWeight.w700),
          h2: style.copyWith(fontSize: 19, fontWeight: FontWeight.w700),
          listBullet: style,
          blockquote: style,
          tableBody: style,
          tableHead: style.copyWith(fontWeight: FontWeight.bold),
          tableColumnWidth: const IntrinsicColumnWidth(),
          code: style.copyWith(
              fontFamily: 'monospace', backgroundColor: Colors.black12),
        ),
        // Do not load untrusted remote images or activate external links from a model reply.
        imageBuilder: (uri, title, alt) => Text(alt ?? '图片', style: style),
      );
}

class _MathSyntax extends md.InlineSyntax {
  _MathSyntax() : super(source);
  static const source =
      r'(?<!\\)(?:\$\$([\s\S]+?)\$\$|\\\[([\s\S]+?)\\\]|\\\(([\s\S]+?)\\\)|\$(?!\$)([^$\n]+?)\$(?![\d$]))';
  static final delimiters = RegExp(source);
  static final _ordinary =
      RegExp(r'[\u3400-\u9fff]|\b\p{L}{4,}\b', unicode: true);

  static bool isFormula(Match match) {
    final dollar = match[4];
    if (dollar == null) return true;
    final text = dollar.trim();
    if (text.startsWith(r'\')) return true;
    return !text.startsWith(RegExp(r'\d+\.\d{2}\b')) &&
        (!_ordinary.hasMatch(text) || text.contains(RegExp(r'[=^_{}\\]')));
  }

  @override
  bool onMatch(md.InlineParser parser, Match match) {
    if (!isFormula(match)) return false;
    final value = (match[1] ?? match[2] ?? match[3] ?? match[4])!.trim();
    if (value.length > 1200) return false;
    final display = match[1] != null || match[2] != null;
    parser.addNode(md.Element.text(display ? 'displaytex' : 'tex', value));
    return true;
  }
}

class _MathBuilder extends MarkdownElementBuilder {
  _MathBuilder(this.display, this.style);
  final bool display;
  final TextStyle style;
  @override
  Widget visitElementAfterWithContext(BuildContext context, md.Element element,
      TextStyle? preferredStyle, TextStyle? parentStyle) {
    return _formula(element.textContent, style, display: display);
  }
}

Widget _formula(String source, TextStyle style, {required bool display}) {
  final formula = Math.tex(source,
      textStyle: style,
      mathStyle: display ? MathStyle.display : MathStyle.text,
      onErrorFallback: (_) => SelectableText(source, style: style));
  return SingleChildScrollView(
      scrollDirection: Axis.horizontal, child: formula);
}

class CodePanel extends StatelessWidget {
  const CodePanel({super.key, required this.code, required this.language});
  final String code;
  final String language;
  static const _languages = {
    'c': 'cpp',
    'c++': 'cpp',
    'cpp': 'cpp',
    'python': 'python',
    'py': 'python',
    'java': 'java'
  };
  static const _color = {
    'keyword': Color(0xffb251ad),
    'string': Color(0xff38763c),
    'number': Color(0xff925519),
    'comment': Color(0xff637385),
    'type': Color(0xff2259a0),
    'built_in': Color(0xff2259a0),
    'literal': Color(0xff7251a0)
  };

  TextSpan _node(hl.Node node) => TextSpan(
        text: node.value,
        children: node.children?.map(_node).toList(),
        style: TextStyle(color: _color[node.className]),
      );

  @override
  Widget build(BuildContext context) {
    final label = language.trim().split(RegExp(r'\s+')).first;
    final syntax = _languages[label.toLowerCase()];
    List<TextSpan>? spans;
    if (syntax != null && code.length < 6000) {
      try {
        spans = hl.highlight
            .parse(code, language: syntax)
            .nodes
            ?.map(_node)
            .toList();
      } catch (_) {/* Fall back to the original string. */}
    }
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
          color: const Color(0xffeef2f8),
          borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(
              child: Text(label.isEmpty ? '代码' : label,
                  overflow: TextOverflow.ellipsis)),
          IconButton(
              tooltip: '复制代码',
              onPressed: () => Clipboard.setData(ClipboardData(text: code)),
              icon: const Icon(Icons.copy, size: 16)),
        ]),
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text.rich(
                TextSpan(text: spans == null ? code : null, children: spans),
                style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    color: Color(0xff182b41)))),
      ]),
    );
  }
}
