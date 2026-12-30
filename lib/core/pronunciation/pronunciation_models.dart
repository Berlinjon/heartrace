/// 发音评估词级错误类型。
enum PronunciationErrorType {
  none('none'),
  omission('omission'),
  insertion('insertion'),
  mispronunciation('mispronunciation'),
  unexpectedBreak('unexpectedBreak'),
  missingBreak('missingBreak'),
  monotone('monotone');

  const PronunciationErrorType(this.value);

  final String value;

  static PronunciationErrorType fromRaw(String? raw) {
    final normalized = raw?.trim().toLowerCase() ?? '';
    return switch (normalized) {
      'omission' => PronunciationErrorType.omission,
      'insertion' => PronunciationErrorType.insertion,
      'mispronunciation' => PronunciationErrorType.mispronunciation,
      'unexpectedbreak' => PronunciationErrorType.unexpectedBreak,
      'missingbreak' => PronunciationErrorType.missingBreak,
      'monotone' => PronunciationErrorType.monotone,
      _ => PronunciationErrorType.none,
    };
  }

  /// 是否属于需要重点标红/提醒的发音或漏多读问题。
  bool get hasIssue =>
      this == PronunciationErrorType.omission ||
      this == PronunciationErrorType.insertion ||
      this == PronunciationErrorType.mispronunciation;
}

/// 音素级评分明细。
class PhonemeScore {
  const PhonemeScore({
    required this.phoneme,
    required this.accuracyScore,
  });

  final String phoneme;
  final double accuracyScore;

  Map<String, dynamic> toJson() => {
    'phoneme': phoneme,
    'accuracyScore': accuracyScore,
  };

  factory PhonemeScore.fromJson(Map<String, dynamic> json) => PhonemeScore(
    phoneme: (json['phoneme'] as String?) ?? '',
    accuracyScore: ((json['accuracyScore'] as num?) ?? 0).toDouble(),
  );
}

/// 词级发音评估明细。
class WordPronunciationScore {
  const WordPronunciationScore({
    required this.word,
    required this.accuracyScore,
    this.errorType = PronunciationErrorType.none,
    this.phonemes = const [],
  });

  final String word;
  final double accuracyScore;
  final PronunciationErrorType errorType;
  final List<PhonemeScore> phonemes;

  Map<String, dynamic> toJson() => {
    'word': word,
    'accuracyScore': accuracyScore,
    'errorType': errorType.value,
    if (phonemes.isNotEmpty)
      'phonemes': phonemes.map((p) => p.toJson()).toList(growable: false),
  };

  factory WordPronunciationScore.fromJson(Map<String, dynamic> json) {
    final rawPhonemes = json['phonemes'];
    return WordPronunciationScore(
      word: (json['word'] as String?) ?? '',
      accuracyScore: ((json['accuracyScore'] as num?) ?? 0).toDouble(),
      errorType: PronunciationErrorType.fromRaw(json['errorType'] as String?),
      phonemes: rawPhonemes is List
          ? rawPhonemes
                .whereType<Map<String, dynamic>>()
                .map(PhonemeScore.fromJson)
                .toList(growable: false)
          : const [],
    );
  }
}

/// 统一发音评估结果（满分 100 分制）。
class PronunciationResult {
  const PronunciationResult({
    required this.overallScore,
    required this.accuracyScore,
    required this.fluencyScore,
    required this.completenessScore,
    this.words = const [],
    this.recognizedText = '',
    this.provider = 'unknown',
    this.assessedAt,
  });

  final double overallScore;
  final double accuracyScore;
  final double fluencyScore;
  final double completenessScore;
  final List<WordPronunciationScore> words;
  final String recognizedText;
  final String provider;
  final DateTime? assessedAt;

  /// 低于 70 分视为需重点巩固，与后续复习调度规则保持一致。
  bool get needsReview => overallScore < 70;

  /// 达到 85 分及以上视为本句掌握良好。
  bool get isMastered => overallScore >= 85;

  Map<String, dynamic> toJson() => {
    'overallScore': overallScore,
    'accuracyScore': accuracyScore,
    'fluencyScore': fluencyScore,
    'completenessScore': completenessScore,
    'words': words.map((w) => w.toJson()).toList(growable: false),
    'recognizedText': recognizedText,
    'provider': provider,
    if (assessedAt != null) 'assessedAt': assessedAt!.toIso8601String(),
  };

  factory PronunciationResult.fromJson(Map<String, dynamic> json) {
    final rawWords = json['words'];
    final rawDate = json['assessedAt'] as String?;
    return PronunciationResult(
      overallScore: ((json['overallScore'] as num?) ?? 0).toDouble(),
      accuracyScore: ((json['accuracyScore'] as num?) ?? 0).toDouble(),
      fluencyScore: ((json['fluencyScore'] as num?) ?? 0).toDouble(),
      completenessScore: ((json['completenessScore'] as num?) ?? 0).toDouble(),
      words: rawWords is List
          ? rawWords
                .whereType<Map<String, dynamic>>()
                .map(WordPronunciationScore.fromJson)
                .toList(growable: false)
          : const [],
      recognizedText: (json['recognizedText'] as String?) ?? '',
      provider: (json['provider'] as String?) ?? 'unknown',
      assessedAt: rawDate == null ? null : DateTime.tryParse(rawDate),
    );
  }
}

/// 发音评估异常类型。
enum PronunciationErrorCode {
  notConfigured,
  invalidKey,
  unsupportedRegion,
  networkError,
  timeout,
  audioInvalid,
  noSpeechDetected,
  serviceError,
}

/// 统一的发音评估异常，供 UI 展示友好中文提示。
class PronunciationException implements Exception {
  const PronunciationException(this.code, this.message, {this.statusCode});

  final PronunciationErrorCode code;
  final String message;
  final int? statusCode;

  @override
  String toString() => 'PronunciationException(${code.name}): $message';
}
