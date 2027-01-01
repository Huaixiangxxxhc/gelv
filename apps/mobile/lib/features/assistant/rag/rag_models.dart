/// RAG 语料文档：来自内置词谱/韵表或在线拉取的诗词库/词典/典故。
class RagDocument {
  const RagDocument({
    required this.id,
    required this.kind,
    required this.title,
    required this.text,
    required this.sourceId,
    required this.version,
    required this.license,
    this.author,
    this.locator,
    required this.trust,
    required this.trustLevel,
    required this.untrusted,
  });

  final String id;

  /// spectrum | rhyme | poetry | lexicon | tongjiazi | allusion
  final String kind;
  final String title;
  final String text;
  final String sourceId;
  final String version;
  final String license;
  final String? author;
  final String? locator;
  final String trust;
  final String trustLevel;
  final bool untrusted;

  bool get isBundled => trust == 'internal_bundled';

  String get searchable => '$title ${author ?? ''} $text'.toLowerCase();

  String get snippet {
    const limit = 160;
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = flat.runes.toList(growable: false);
    if (runes.length <= limit) {
      return flat;
    }
    return '${String.fromCharCodes(runes.take(limit - 1))}…';
  }
}

class RagHit {
  const RagHit(
    this.document,
    this.score, {
    this.lexicalScore = 0,
    this.semanticScore = 0,
  });

  final RagDocument document;
  final double score;
  final double lexicalScore;
  final double semanticScore;
}
