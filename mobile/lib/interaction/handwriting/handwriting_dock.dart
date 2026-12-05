import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'handwriting_panel.dart';
import 'ink_document.dart';

class HandwritingDock extends StatefulWidget {
  const HandwritingDock({
    super.key,
    required this.document,
    required this.chat,
    required this.open,
    required this.recording,
    required this.keyboardVisible,
    required this.onClose,
    this.reference,
    this.actions,
  });

  final InkDocument document;
  final Widget chat;
  final Widget? reference;
  final WidgetBuilder? actions;
  final bool open;
  final bool recording;
  final bool keyboardVisible;
  final VoidCallback onClose;

  @override
  State<HandwritingDock> createState() => _HandwritingDockState();
}

class _HandwritingDockState extends State<HandwritingDock> {
  double _widthFraction = .50;
  double _heightFraction = .46;

  Future<void> _fullscreen() async {
    final document = widget.document;
    document.finishGesture();
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: HandwritingPanel(
            document: document,
            actions: widget.actions,
            onClose: () => Navigator.pop(context),
          ),
        ),
      ),
    ));
    if (mounted) document.finishGesture();
  }

  Widget _panel({ValueChanged<double>? resize}) => HandwritingPanel(
        document: widget.document,
        onClose: widget.onClose,
        onFullscreen: _fullscreen,
        actions: widget.actions,
        onResize: resize,
      );

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return LayoutBuilder(builder: (context, bounds) {
      final width = bounds.maxWidth;
      final height = bounds.maxHeight;
      final split = widget.open && width >= 850 && screen.width > screen.height;
      final bottom = widget.open && !split && !widget.keyboardVisible;
      final maxWidthFraction = ((width - 355) / width).clamp(.34, .66);
      final panelWidth = width * _widthFraction.clamp(.34, maxWidthFraction);
      final minChatHeight = widget.recording ? 265 : 218;
      final panelHeight = (height * _heightFraction)
          .clamp(0.0, (height - minChatHeight).clamp(0.0, height));
      void resizeWidth(double delta) {
        setState(() {
          _widthFraction =
              ((_widthFraction.clamp(.34, maxWidthFraction) * width + delta) /
                      width)
                  .clamp(.34, maxWidthFraction);
        });
      }

      return Row(children: [
        if (split) ...[
          SizedBox(
            key: const Key('handwriting-split-panel'),
            width: panelWidth,
            child: _panel(),
          ),
          Semantics(
            label: '调整手写板与聊天区域宽度',
            onIncrease: () => resizeWidth(32),
            onDecrease: () => resizeWidth(-32),
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                key: const Key('handwriting-split-divider'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (details) =>
                    resizeWidth(details.delta.dx),
                child: const SizedBox(
                  width: 16,
                  height: double.infinity,
                  child: Center(
                    child: SizedBox(
                      width: 4,
                      height: 42,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xffbac9da),
                          borderRadius: BorderRadius.all(Radius.circular(3)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        Expanded(
          key: const ValueKey('handwriting-chat-layout'),
          child: Column(children: [
            Expanded(child: widget.chat),
            if (bottom && panelHeight >= 135)
              SizedBox(
                key: const Key('handwriting-bottom-panel'),
                height: panelHeight,
                width: double.infinity,
                child: _panel(
                  resize: (delta) => setState(() {
                    _heightFraction =
                        ((panelHeight - delta) / height).clamp(.24, .68);
                  }),
                ),
              )
            else if (bottom)
              ColoredBox(
                color: AppColors.card,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: _fullscreen,
                      icon: const Icon(Icons.fullscreen),
                      label: const Text('全屏书写'),
                    ),
                    IconButton(
                      tooltip: '收起手写板',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
          ]),
        ),
        if (widget.reference case final Widget reference) ...[
          const VerticalDivider(width: 1),
          SizedBox(width: 300, child: reference),
        ],
      ]);
    });
  }
}
