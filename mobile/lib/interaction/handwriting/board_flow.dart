import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import 'board_review.dart';
import 'ink_document.dart';

class ConfirmedBoard {
  const ConfirmedBoard(this.image, this.revision, this.review);

  final Uint8List image;
  final int revision;
  final ReviewedBoard review;
}

class BoardFlow extends ChangeNotifier {
  BoardFlow(this.document) {
    document.toolsChanged.addListener(notifyListeners);
  }

  final InkDocument document;
  ConfirmedBoard? _approved;
  bool _disposed = false;
  bool busy = false;

  ConfirmedBoard? get current =>
      _approved?.revision == document.revision ? _approved : null;
  bool get stale => _approved != null && current == null;

  Future<void> openReview(BuildContext context, ApiClient? client, int? session,
      {bool manual = false, bool edit = false}) async {
    if (busy) return;
    document.finishGesture();
    if (document.strokes.isEmpty) return;
    busy = true;
    notifyListeners();
    final revision = document.revision;
    final previous = current;
    try {
      final png = previous?.image ?? await document.exportPng();
      List<BoardBlock> initial = const [];
      if (edit && previous != null) {
        initial = previous.review.blocks;
      } else if (!manual && client != null && session != null) {
        final result =
            await client.postPng('/sessions/$session/board/recognize', png);
        initial = (result['blocks'] as List)
            .map((row) => BoardBlock.fromJson(row as Map))
            .toList();
      }
      if (_disposed || !context.mounted) return;
      if (revision != document.revision) {
        _message(context, '笔迹已有变化，请按新板书重新识别。');
        return;
      }
      final approved = await Navigator.of(context).push<ReviewedBoard>(
        MaterialPageRoute(
          builder: (_) => BoardReview(
            image: png,
            initial: initial,
            asTeaching: previous?.review.asTeaching ?? false,
          ),
        ),
      );
      if (_disposed || approved == null) return;
      if (revision == document.revision) {
        _approved = ConfirmedBoard(png, revision, approved);
      }
    } on ApiException catch (error) {
      if (context.mounted) {
        _message(context, error.message,
            retry: () => openReview(context, client, session, manual: true));
      }
    } catch (_) {
      if (context.mounted) _message(context, '板书暂时无法读取，请重试。');
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _message(BuildContext context, String text, {VoidCallback? retry}) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(text),
        action: retry == null
            ? null
            : SnackBarAction(label: '手动转录', onPressed: retry),
      ));

  @override
  void dispose() {
    _disposed = true;
    document.toolsChanged.removeListener(notifyListeners);
    super.dispose();
  }
}
