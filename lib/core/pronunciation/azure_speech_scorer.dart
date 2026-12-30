import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'pronunciation_config.dart';
import 'pronunciation_models.dart';
import 'pronunciation_scorer.dart';

/// 构造 Azure Speech `Pronunciation-Assessment` Base64 请求头。
String buildAzurePronunciationHeader({
  required String referenceText,
  String gradingSystem = 'HundredMark',
  String granularity = 'Phoneme',
  String dimension = 'Comprehensive',
  bool enableMiscue = true,
}) {
  final payload = <String, dynamic>{
    'ReferenceText': referenceText.trim(),
    'GradingSystem': gradingSystem,
    'Granularity': granularity,
    'Dimension': dimension,
    'EnableMiscue': enableMiscue,
  };
  return base64Encode(utf8.encode(jsonEncode(payload)));
}

/// 解析 Azure Speech 短音频 REST 接口返回的 JSON。
PronunciationResult parseAzurePronunciationResponse(
  Map<String, dynamic> body, {
  DateTime? now,
}) {
  final status = (body['RecognitionStatus'] as String?)?.trim() ?? '';
  if (status == 'NoMatch' || status == 'InitialSilenceTimeout') {
    throw const PronunciationException(
      PronunciationErrorCode.noSpeechDetected,
      '未检测到清晰人声，请靠近麦克风后重录再试',
    );
  }
  if (status.isNotEmpty && status != 'Success') {
    throw PronunciationException(
      PronunciationErrorCode.serviceError,
      '语音识别未成功（$status），请稍后重试',
    );
  }

  final nBest = body['NBest'];
  if (nBest is! List || nBest.isEmpty || nBest.first is! Map) {
    throw const PronunciationException(
      PronunciationErrorCode.serviceError,
      '服务端未返回有效评分结果，请检查所选区域是否支持发音评估',
    );
  }

  final best = Map<String, dynamic>.from(nBest.first as Map);
  final assessmentRaw = best['PronunciationAssessment'];
  final assessment = assessmentRaw is Map
      ? Map<String, dynamic>.from(assessmentRaw)
      : best;

  final overall = _readDouble(assessment, ['PronScore', 'OverallScore']);
  final accuracy = _readDouble(assessment, ['AccuracyScore']);
  final fluency = _readDouble(assessment, ['FluencyScore']);
  final completeness = _readDouble(assessment, ['CompletenessScore']);

  if (overall == null && accuracy == null) {
    throw const PronunciationException(
      PronunciationErrorCode.unsupportedRegion,
      '返回结果缺少评分字段，当前区域可能暂不支持发音评估，建议改选 eastus 或 westus',
    );
  }

  final words = <WordPronunciationScore>[];
  final rawWords = best['Words'];
  if (rawWords is List) {
    for (final entry in rawWords) {
      if (entry is! Map) continue;
      final wordMap = Map<String, dynamic>.from(entry);
      final wordAssessRaw = wordMap['PronunciationAssessment'];
      final wordAssess = wordAssessRaw is Map
          ? Map<String, dynamic>.from(wordAssessRaw)
          : wordMap;

      final phonemes = <PhonemeScore>[];
      final rawPhonemes = wordMap['Phonemes'];
      if (rawPhonemes is List) {
        for (final pEntry in rawPhonemes) {
          if (pEntry is! Map) continue;
          final pMap = Map<String, dynamic>.from(pEntry);
          final pAssessRaw = pMap['PronunciationAssessment'];
          final pAssess = pAssessRaw is Map
              ? Map<String, dynamic>.from(pAssessRaw)
              : pMap;
          phonemes.add(
            PhonemeScore(
              phoneme: (pMap['Phoneme'] as String?) ?? '',
              accuracyScore: _readDouble(pAssess, ['AccuracyScore']) ?? 0,
            ),
          );
        }
      }

      words.add(
        WordPronunciationScore(
          word: (wordMap['Word'] as String?) ?? '',
          accuracyScore: _readDouble(wordAssess, ['AccuracyScore']) ?? 0,
          errorType: PronunciationErrorType.fromRaw(
            wordAssess['ErrorType'] as String?,
          ),
          phonemes: phonemes,
        ),
      );
    }
  }

  return PronunciationResult(
    overallScore: overall ?? accuracy ?? 0,
    accuracyScore: accuracy ?? overall ?? 0,
    fluencyScore: fluency ?? 0,
    completenessScore: completeness ?? 0,
    words: words,
    recognizedText: (best['Display'] as String?) ??
        (body['DisplayText'] as String?) ??
        '',
    provider: 'azure_speech',
    assessedAt: now ?? DateTime.now(),
  );
}

double? _readDouble(Map<String, dynamic> map, List<String> keys) {
  for (final k in keys) {
    final value = map[k];
    if (value is num) return value.toDouble();
  }
  return null;
}

/// Azure Speech 短音频发音评估实现（BYOK，设备直连 Azure，不经过 HearTrace 服务器）。
class AzureSpeechScorer implements PronunciationScorer {
  AzureSpeechScorer({
    required PronunciationConfig config,
    HttpClient? httpClient,
    Duration timeout = const Duration(seconds: 20),
  }) : _config = config,
       _httpClient = httpClient ?? HttpClient(),
       _ownsClient = httpClient == null,
       _timeout = timeout;

  final PronunciationConfig _config;
  final HttpClient _httpClient;
  final bool _ownsClient;
  final Duration _timeout;

  @override
  String get providerId => 'azure_speech';

  @override
  bool get isConfigured => _config.isReady;

  /// 验证 Key 与 Region 是否有效（调用 Azure 签发 Token 接口，不消耗识别额度）。
  Future<void> verifyConnection() async {
    if (!_config.hasCredentials) {
      throw const PronunciationException(
        PronunciationErrorCode.notConfigured,
        '请先填写 Azure Speech Key 和区域（Region）',
      );
    }

    final uri = Uri.https(
      '${_config.normalizedRegion}.api.cognitive.microsoft.com',
      '/sts/v1.0/issueToken',
    );

    try {
      final request = await _httpClient.postUrl(uri).timeout(_timeout);
      request.headers.set('Ocp-Apim-Subscription-Key', _config.normalizedKey);
      request.headers.set('Content-Length', '0');
      final response = await request.close().timeout(_timeout);
      await response.drain<void>();

      if (response.statusCode == 200) return;
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw PronunciationException(
          PronunciationErrorCode.invalidKey,
          'Key 无效或与所选区域不匹配（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }
      if (response.statusCode == 404) {
        throw PronunciationException(
          PronunciationErrorCode.unsupportedRegion,
          '区域标识无效或服务不可用，请检查 Region 拼写（如 eastus）',
          statusCode: response.statusCode,
        );
      }
      throw PronunciationException(
        PronunciationErrorCode.serviceError,
        '连通性测试失败（HTTP ${response.statusCode}）',
        statusCode: response.statusCode,
      );
    } on PronunciationException {
      rethrow;
    } on TimeoutException {
      throw const PronunciationException(
        PronunciationErrorCode.timeout,
        '连接 Azure 超时，请检查网络或代理设置',
      );
    } on SocketException {
      throw const PronunciationException(
        PronunciationErrorCode.networkError,
        '无法连接到 Azure 服务，请检查网络或 Region 拼写',
      );
    }
  }

  @override
  Future<PronunciationResult> assess({
    required File wavFile,
    required String referenceText,
    String locale = kDefaultPronunciationLocale,
  }) async {
    if (!isConfigured) {
      throw const PronunciationException(
        PronunciationErrorCode.notConfigured,
        '请先在「设置 → 发音评估」中开启并配置 Azure Speech Key',
      );
    }
    if (!wavFile.existsSync()) {
      throw const PronunciationException(
        PronunciationErrorCode.audioInvalid,
        '录音文件不存在，请重新跟读录制',
      );
    }
    final audioBytes = await wavFile.readAsBytes();
    if (audioBytes.length <= 44) {
      throw const PronunciationException(
        PronunciationErrorCode.audioInvalid,
        '录音内容为空或过短，请重新录制',
      );
    }

    final effectiveLocale =
        locale.trim().isEmpty ? _config.normalizedLocale : locale.trim();
    final uri = Uri.https(
      '${_config.normalizedRegion}.stt.speech.microsoft.com',
      '/speech/recognition/conversation/cognitiveservices/v1',
      {'language': effectiveLocale, 'format': 'detailed'},
    );

    try {
      final request = await _httpClient.postUrl(uri).timeout(_timeout);
      request.headers.set('Ocp-Apim-Subscription-Key', _config.normalizedKey);
      request.headers.set(
        'Content-Type',
        'audio/wav; codecs=audio/pcm; samplerate=16000',
      );
      request.headers.set('Accept', 'application/json');
      request.headers.set(
        'Pronunciation-Assessment',
        buildAzurePronunciationHeader(referenceText: referenceText),
      );
      request.headers.set('Cache-Control', 'no-cache');
      request.add(audioBytes);

      final response = await request.close().timeout(_timeout);
      final rawText = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);

      if (response.statusCode == 401 || response.statusCode == 403) {
        throw PronunciationException(
          PronunciationErrorCode.invalidKey,
          'Azure Key 无效或无权限（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }
      if (response.statusCode == 404) {
        throw PronunciationException(
          PronunciationErrorCode.unsupportedRegion,
          '所选区域不支持或地址无效（HTTP 404），建议尝试 eastus / westus',
          statusCode: response.statusCode,
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw PronunciationException(
          PronunciationErrorCode.serviceError,
          '发音评估请求失败（HTTP ${response.statusCode}）',
          statusCode: response.statusCode,
        );
      }

      final decoded = jsonDecode(rawText);
      if (decoded is! Map<String, dynamic>) {
        throw const PronunciationException(
          PronunciationErrorCode.serviceError,
          '服务端返回格式异常',
        );
      }
      return parseAzurePronunciationResponse(decoded);
    } on PronunciationException {
      rethrow;
    } on TimeoutException {
      throw const PronunciationException(
        PronunciationErrorCode.timeout,
        '发音评估超时，您仍可先在本地对比原声与自己的录音',
      );
    } on SocketException {
      throw const PronunciationException(
        PronunciationErrorCode.networkError,
        '当前无法连接评估服务，请检查网络后重试',
      );
    } on FormatException {
      throw const PronunciationException(
        PronunciationErrorCode.serviceError,
        '服务端返回数据解析失败',
      );
    }
  }

  @override
  void dispose() {
    if (_ownsClient) {
      _httpClient.close(force: true);
    }
  }
}
