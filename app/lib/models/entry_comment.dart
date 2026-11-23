class EntryComment {
  final int? id;
  final int entryId;
  final int createdAt;
  final String body;
  final String author; // 'me' | 'fish'
  final int? quoteId; // 引用了哪条评论

  const EntryComment({
    this.id,
    required this.entryId,
    required this.createdAt,
    required this.body,
    this.author = 'me',
    this.quoteId,
  });

  bool get isFish => author == 'fish';

  Map<String, Object?> toMap() => {
        'entry_id': entryId,
        'created_at': createdAt,
        'body': body,
        'author': author,
        'quote_id': quoteId,
      };

  static EntryComment fromMap(Map<String, Object?> m) => EntryComment(
        id: m['id'] as int?,
        entryId: m['entry_id'] as int,
        createdAt: m['created_at'] as int,
        body: m['body'] as String,
        author: m['author'] as String? ?? 'me',
        quoteId: m['quote_id'] as int?,
      );
}
