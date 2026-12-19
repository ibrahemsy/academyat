/// Structured, provider-neutral lesson content contract.
///
/// Records can be prepared by staff or generated as drafts, but client-side
/// status is not authorization. Production publication must be enforced by a
/// trusted backend after checking staff permissions and source-content rights.
enum LessonPublicationStatus { draft, awaitingReview, approved, rejected, published }

enum LessonBlockType { explanation, keyPoint, example, vocabulary, audio, video }

class LessonContentBlock {
  const LessonContentBlock({
    required this.id,
    required this.type,
    required this.text,
    this.mediaObjectPath,
  });

  final String id;
  final LessonBlockType type;
  final String text;
  /// Private object path, never a public or signed URL.
  final String? mediaObjectPath;

  void validate() {
    if (id.trim().isEmpty || text.trim().isEmpty) {
      throw ArgumentError('Every lesson block requires an ID and content.');
    }
    if ((type == LessonBlockType.audio || type == LessonBlockType.video) &&
        (mediaObjectPath == null || mediaObjectPath!.trim().isEmpty)) {
      throw ArgumentError('Audio and video blocks require a private media object path.');
    }
    if (mediaObjectPath != null &&
        (mediaObjectPath!.startsWith('http://') ||
            mediaObjectPath!.startsWith('https://'))) {
      throw ArgumentError('Store a private object path, not a public media URL.');
    }
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type.name,
        'text': text,
        'mediaObjectPath': mediaObjectPath,
      };

  factory LessonContentBlock.fromMap(Map<String, Object?> map) {
    final typeName = map['type'] as String?;
    final type = LessonBlockType.values.where((value) => value.name == typeName);
    if (type.isEmpty) throw FormatException('Unknown lesson block type: $typeName');
    final block = LessonContentBlock(
      id: map['id'] as String,
      type: type.first,
      text: map['text'] as String,
      mediaObjectPath: map['mediaObjectPath'] as String?,
    );
    block.validate();
    return block;
  }
}

class LessonContentRecord {
  LessonContentRecord({
    required this.id,
    required this.academyId,
    required this.curriculumId,
    required this.languageTag,
    required this.title,
    required List<String> learningObjectives,
    required List<LessonContentBlock> blocks,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.reviewerUid,
    this.reviewNote,
    this.sourceImportId,
  })  : learningObjectives = List.unmodifiable(learningObjectives),
        blocks = List.unmodifiable(blocks) {
    validate();
  }

  final String id;
  final String academyId;
  final String curriculumId;
  final String languageTag;
  final String title;
  final List<String> learningObjectives;
  final List<LessonContentBlock> blocks;
  final LessonPublicationStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? reviewerUid;
  final String? reviewNote;
  final String? sourceImportId;

  void validate() {
    if ([id, academyId, curriculumId, languageTag, title].any((v) => v.trim().isEmpty)) {
      throw ArgumentError('Lesson identity, language, and title are required.');
    }
    if (learningObjectives.isEmpty ||
        learningObjectives.any((objective) => objective.trim().isEmpty)) {
      throw ArgumentError('At least one non-empty learning objective is required.');
    }
    if (blocks.isEmpty) throw ArgumentError('A lesson must contain at least one content block.');
    if (updatedAt.isBefore(createdAt)) {
      throw ArgumentError('updatedAt cannot be earlier than createdAt.');
    }
    for (final block in blocks) {
      block.validate();
    }
    if ((status == LessonPublicationStatus.approved ||
            status == LessonPublicationStatus.published ||
            status == LessonPublicationStatus.rejected) &&
        (reviewerUid == null || reviewerUid!.trim().isEmpty)) {
      throw ArgumentError('A reviewer identity is required for reviewed content.');
    }
    if (status == LessonPublicationStatus.rejected &&
        (reviewNote == null || reviewNote!.trim().isEmpty)) {
      throw ArgumentError('Rejected content requires a review note.');
    }
  }

  LessonContentRecord transitionTo(
    LessonPublicationStatus next, {
    required DateTime at,
    String? reviewerUid,
    String? reviewNote,
  }) {
    final allowed = switch (status) {
      LessonPublicationStatus.draft => {LessonPublicationStatus.awaitingReview},
      LessonPublicationStatus.awaitingReview => {
          LessonPublicationStatus.approved,
          LessonPublicationStatus.rejected,
        },
      LessonPublicationStatus.approved => {LessonPublicationStatus.published},
      LessonPublicationStatus.rejected || LessonPublicationStatus.published => <LessonPublicationStatus>{},
    };
    if (!allowed.contains(next)) {
      throw StateError('Invalid lesson publication transition: ${status.name} -> ${next.name}.');
    }
    if (at.isBefore(updatedAt)) throw ArgumentError('Transition time cannot move backwards.');
    if ((next == LessonPublicationStatus.approved ||
            next == LessonPublicationStatus.rejected) &&
        (reviewerUid == null || reviewerUid.trim().isEmpty)) {
      throw ArgumentError('An authenticated reviewer is required.');
    }
    if (next == LessonPublicationStatus.rejected &&
        (reviewNote == null || reviewNote.trim().isEmpty)) {
      throw ArgumentError('A rejection reason is required.');
    }
    return LessonContentRecord(
      id: id,
      academyId: academyId,
      curriculumId: curriculumId,
      languageTag: languageTag,
      title: title,
      learningObjectives: learningObjectives,
      blocks: blocks,
      status: next,
      createdAt: createdAt,
      updatedAt: at,
      reviewerUid: reviewerUid ?? this.reviewerUid,
      reviewNote: reviewNote ?? this.reviewNote,
      sourceImportId: sourceImportId,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'academyId': academyId,
        'curriculumId': curriculumId,
        'languageTag': languageTag,
        'title': title,
        'learningObjectives': learningObjectives,
        'blocks': blocks.map((block) => block.toMap()).toList(),
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'reviewerUid': reviewerUid,
        'reviewNote': reviewNote,
        'sourceImportId': sourceImportId,
      };

  factory LessonContentRecord.fromMap(Map<String, Object?> map) {
    final statusName = map['status'] as String?;
    final statuses = LessonPublicationStatus.values.where((value) => value.name == statusName);
    if (statuses.isEmpty) throw FormatException('Unknown lesson publication status: $statusName');
    final rawObjectives = map['learningObjectives'] as List<Object?>;
    final rawBlocks = map['blocks'] as List<Object?>;
    return LessonContentRecord(
      id: map['id'] as String,
      academyId: map['academyId'] as String,
      curriculumId: map['curriculumId'] as String,
      languageTag: map['languageTag'] as String,
      title: map['title'] as String,
      learningObjectives: rawObjectives.cast<String>(),
      blocks: rawBlocks
          .map((value) => LessonContentBlock.fromMap((value as Map).cast<String, Object?>()))
          .toList(),
      status: statuses.first,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: DateTime.parse(map['updatedAt'] as String),
      reviewerUid: map['reviewerUid'] as String?,
      reviewNote: map['reviewNote'] as String?,
      sourceImportId: map['sourceImportId'] as String?,
    );
  }
}
