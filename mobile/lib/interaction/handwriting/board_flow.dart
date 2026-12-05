import 'dart:convert';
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

  Map<String, Object?> submission(ConfirmedBoard board, String voiceText) {
    if (!identical(board, current)) throw StateError('板书已变化，请重新确认。');
    return {
      'confirmed': true,
      'png': base64Encode(board.image),
      'ink': document.toJson(),
      'blocks': board.review.blocks.map((block) => block.toJson()).toList(),
      'mode': board.review.asTeaching ? 'teaching' : 'reference',
      'voice_text': voiceText,
    };
  }

  Future<void> restoreReview(List<BoardBlock> blocks, bool asTeaching) async {
    if (blocks.isEmpty || document.strokes.isEmpty) return;
    final revision = document.revision;
    final png = await document.exportPng();
    if (_disposed || document.revision != revision) return;
    _approved =
        ConfirmedBoard(png, revision, ReviewedBoard(blocks, asTeaching));
    notifyListeners();
  }

  void discardConfirmation() {
    _approved = null;
    notifyListeners();
  }

  void sent(int revision) {
    final unchanged = document.revision == revision;
    _approved = null;
    if (unchanged) {
      document
          .restore({'version': 1, 'width': 1000, 'height': 680, 'strokes': []});
    } else {
      notifyListeners();
    }
  }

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
