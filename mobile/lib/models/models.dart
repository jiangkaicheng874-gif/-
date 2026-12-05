enum Basis { weak, normal, strong }

extension BasisLabel on Basis {
  String get label => switch (this) {
        Basis.weak => '基础薄弱',
        Basis.normal => '基础一般',
        Basis.strong => '基础扎实',
      };
}

enum Role { user, student, teacher }

class ChatMessage {
  ChatMessage(this.role, this.text,
      {this.id, this.quoteId, this.speakable = false, this.hasBoard = false});
  final int? id;
  final int? quoteId;
  final bool speakable;
  final bool hasBoard;
  final Role role;
  final String text;
}

/// 知识点中的一个关键概念，用于 Mock 规则引擎识别用户讲解覆盖情况
class Concept {
  const Concept({
    required this.key,
    required this.name,
    required this.keywords,
    required this.followUp,
    required this.ack,
    required this.hints,
  });

  final String key;
  final String name;
  final List<String> keywords;
  final String followUp;
  final String ack;
  final List<String> hints;
}

class KnowledgePoint {
  const KnowledgePoint({
    required this.id,
    required this.title,
    required this.subject,
    required this.question,
    required this.materials,
    required this.prerequisites,
    required this.misconceptions,
    required this.tips,
  });

  final String id;
  final String title;
  final String subject;
  final String question;
  final Map<Basis, List<String>> materials;
  final Map<Basis, List<String>> prerequisites;
  final List<String> misconceptions;
  final List<String> tips;
}

class TeachingRecord {
  const TeachingRecord({
    required this.title,
    required this.date,
    required this.covered,
    required this.total,
    required this.hintsUsed,
  });

  final String title;
  final String date;
  final int covered;
  final int total;
  final int hintsUsed;
}
