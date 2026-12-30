import 'dart:convert';
import 'dart:io';

/// 查词结果来源。
enum WordLookupSource {
  offline('离线词库'),
  online('在线词典');

  const WordLookupSource(this.label);

  final String label;
}

/// 单词查词结果条目。
class WordLookupEntry {
  const WordLookupEntry({
    required this.word,
    required this.definition,
    required this.source,
    this.phonetic = '',
    this.partOfSpeech = '',
    this.example,
  });

  final String word;
  final String phonetic;
  final String partOfSpeech;
  final String definition;
  final String? example;
  final WordLookupSource source;

  /// 生成适合自动预填到生词备注的精简释义。
  String get conciseNote =>
      partOfSpeech.isNotEmpty ? '$partOfSpeech $definition' : definition;
}

/// 供测试覆写的轻量 HTTP GET 回调。
typedef DictionaryHttpGet =
    Future<({int statusCode, String body})> Function(Uri uri);

/// 混合查词服务（方案 A）：
/// 1. 优先命中内置精简离线高频词库（零流量、毫秒级）；
/// 2. 未命中且用户显式开启「在线词典增强」时，请求免费开放的 Free Dictionary API；
/// 3. 同时提供外部词典（欧路网页版 / 剑桥双语）快捷跳转链接。
class WordDictionaryService {
  WordDictionaryService({DictionaryHttpGet? httpGet})
    : _httpGet = httpGet ?? _defaultHttpGet;

  final DictionaryHttpGet _httpGet;

  static Uri buildEudicWebUrl(String word) =>
      Uri.https('dict.eudic.net', '/dicts/en/${word.trim().toLowerCase()}');

  static Uri buildCambridgeWebUrl(String word) => Uri.https(
    'dictionary.cambridge.org',
    '/dictionary/english-chinese-simplified/${word.trim().toLowerCase()}',
  );

  /// 仅查询内置离线核心词库（支持简单词形还原）。
  WordLookupEntry? lookupOffline(String rawWord) {
    final normalized = _normalize(rawWord);
    if (normalized.isEmpty) return null;

    final direct = _kOfflineCoreDictionary[normalized];
    if (direct != null) {
      return _toOfflineEntry(normalized, direct);
    }
    for (final stem in _candidateStems(normalized)) {
      final hit = _kOfflineCoreDictionary[stem];
      if (hit != null) {
        return _toOfflineEntry(stem, hit);
      }
    }
    return null;
  }

  /// 综合查询：先查离线词库；若未命中且 [allowOnline] 为 `true`，再查在线开放词典。
  Future<WordLookupEntry?> lookup(
    String rawWord, {
    required bool allowOnline,
  }) async {
    final offline = lookupOffline(rawWord);
    if (offline != null) return offline;
    if (!allowOnline) return null;

    final normalized = _normalize(rawWord);
    if (normalized.isEmpty) return null;

    try {
      final uri = Uri.https(
        'api.dictionaryapi.dev',
        '/api/v2/entries/en/$normalized',
      );
      final resp = await _httpGet(uri);
      if (resp.statusCode != 200) return null;
      return parseFreeDictionaryResponse(normalized, resp.body);
    } catch (_) {
      return null;
    }
  }

  static WordLookupEntry? parseFreeDictionaryResponse(
    String fallbackWord,
    String body,
  ) {
    final decoded = jsonDecode(body);
    if (decoded is! List || decoded.isEmpty) return null;
    final first = decoded.first;
    if (first is! Map) return null;

    final word = (first['word'] as String?)?.trim();
    var phonetic = (first['phonetic'] as String?)?.trim() ?? '';
    if (phonetic.isEmpty && first['phonetics'] is List) {
      for (final p in first['phonetics'] as List) {
        if (p is Map && p['text'] is String) {
          final text = (p['text'] as String).trim();
          if (text.isNotEmpty) {
            phonetic = text;
            break;
          }
        }
      }
    }

    String pos = '';
    String definition = '';
    String? example;
    if (first['meanings'] is List) {
      for (final m in first['meanings'] as List) {
        if (m is! Map) continue;
        final defs = m['definitions'];
        if (defs is! List || defs.isEmpty) continue;
        final d0 = defs.first;
        if (d0 is! Map) continue;
        final defText = (d0['definition'] as String?)?.trim() ?? '';
        if (defText.isNotEmpty) {
          pos = (m['partOfSpeech'] as String?)?.trim() ?? '';
          definition = defText;
          final ex = (d0['example'] as String?)?.trim();
          if (ex != null && ex.isNotEmpty) example = ex;
          break;
        }
      }
    }
    if (definition.isEmpty) return null;

    return WordLookupEntry(
      word: (word != null && word.isNotEmpty) ? word : fallbackWord,
      phonetic: phonetic,
      partOfSpeech: pos,
      definition: definition,
      example: example,
      source: WordLookupSource.online,
    );
  }

  static String _normalize(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r"^[^a-z]+|[^a-z]+$"), '');

  static Iterable<String> _candidateStems(String word) sync* {
    if (word.length <= 3) return;
    if (word.endsWith('ies') && word.length > 4) {
      yield '${word.substring(0, word.length - 3)}y';
    }
    if (word.endsWith('es') && word.length > 4) {
      yield word.substring(0, word.length - 2);
    }
    if (word.endsWith('s') && !word.endsWith('ss')) {
      yield word.substring(0, word.length - 1);
    }
    if (word.endsWith('ing') && word.length > 5) {
      final base = word.substring(0, word.length - 3);
      yield base;
      yield '${base}e';
    }
    if (word.endsWith('ed') && word.length > 4) {
      final base = word.substring(0, word.length - 2);
      yield base;
      yield '${base}e';
    }
  }

  static WordLookupEntry _toOfflineEntry(
    String word,
    ({String phonetic, String pos, String zh}) raw,
  ) => WordLookupEntry(
    word: word,
    phonetic: raw.phonetic,
    partOfSpeech: raw.pos,
    definition: raw.zh,
    source: WordLookupSource.offline,
  );

  static Future<({int statusCode, String body})> _defaultHttpGet(
    Uri uri,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(const Duration(seconds: 6));
      final body = await res.transform(utf8.decoder).join();
      return (statusCode: res.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }
}

/// 精简离线高频核心词表（纯本地零流量，覆盖日常精听、播客与高频学习词汇）。
const Map<String, ({String phonetic, String pos, String zh})>
_kOfflineCoreDictionary = {
  'ability': (phonetic: '/əˈbɪləti/', pos: 'n.', zh: '能力；才能'),
  'accurate': (phonetic: '/ˈækjərət/', pos: 'adj.', zh: '准确的；精确的'),
  'achieve': (phonetic: '/əˈtʃiːv/', pos: 'v.', zh: '实现；达到'),
  'active': (phonetic: '/ˈæktɪv/', pos: 'adj.', zh: '积极的；主动的'),
  'adapt': (phonetic: '/əˈdæpt/', pos: 'v.', zh: '适应；改编'),
  'advantage': (phonetic: '/ədˈvæntɪdʒ/', pos: 'n.', zh: '优势；有利条件'),
  'analyze': (phonetic: '/ˈænəlaɪz/', pos: 'v.', zh: '分析；解析'),
  'approach': (phonetic: '/əˈproʊtʃ/', pos: 'n./v.', zh: '方法；接近'),
  'attention': (phonetic: '/əˈtenʃn/', pos: 'n.', zh: '注意力；关注'),
  'audience': (phonetic: '/ˈɔːdiəns/', pos: 'n.', zh: '听众；受众'),
  'available': (phonetic: '/əˈveɪləbl/', pos: 'adj.', zh: '可用的；可获得的'),
  'balance': (phonetic: '/ˈbæləns/', pos: 'n./v.', zh: '平衡；权衡'),
  'benefit': (phonetic: '/ˈbenɪfɪt/', pos: 'n./v.', zh: '益处；受益'),
  'brief': (phonetic: '/briːf/', pos: 'adj.', zh: '简短的；简洁的'),
  'capture': (phonetic: '/ˈkæptʃər/', pos: 'v.', zh: '捕捉；记录'),
  'challenge': (phonetic: '/ˈtʃælɪndʒ/', pos: 'n./v.', zh: '挑战；质疑'),
  'clarity': (phonetic: '/ˈklærəti/', pos: 'n.', zh: '清晰；明晰'),
  'commute': (phonetic: '/kəˈmjuːt/', pos: 'v./n.', zh: '通勤；上下班往返'),
  'compare': (phonetic: '/kəmˈper/', pos: 'v.', zh: '比较；对比'),
  'complex': (phonetic: '/kəmˈpleks/', pos: 'adj.', zh: '复杂的'),
  'comprehension': (phonetic: '/ˌkɑːmprɪˈhenʃn/', pos: 'n.', zh: '理解；领悟'),
  'concept': (phonetic: '/ˈkɑːnsept/', pos: 'n.', zh: '概念；观念'),
  'confidence': (phonetic: '/ˈkɑːnfɪdəns/', pos: 'n.', zh: '信心；自信'),
  'consistent': (phonetic: '/kənˈsɪstənt/', pos: 'adj.', zh: '持续的；一贯的'),
  'context': (phonetic: '/ˈkɑːntekst/', pos: 'n.', zh: '语境；上下文'),
  'contrast': (phonetic: '/ˈkɑːntræst/', pos: 'n./v.', zh: '对比；差异'),
  'crucial': (phonetic: '/ˈkruːʃl/', pos: 'adj.', zh: '至关重要的'),
  'culture': (phonetic: '/ˈkʌltʃər/', pos: 'n.', zh: '文化'),
  'curious': (phonetic: '/ˈkjʊriəs/', pos: 'adj.', zh: '好奇的'),
  'daily': (phonetic: '/ˈdeɪli/', pos: 'adj./adv.', zh: '每日的；日常地'),
  'decision': (phonetic: '/dɪˈsɪʒn/', pos: 'n.', zh: '决定；决策'),
  'deliberate': (phonetic: '/dɪˈlɪbərət/', pos: 'adj.', zh: '刻意的；深思熟虑的'),
  'detail': (phonetic: '/ˈdiːteɪl/', pos: 'n.', zh: '细节；详情'),
  'develop': (phonetic: '/dɪˈveləp/', pos: 'v.', zh: '发展；培养'),
  'effective': (phonetic: '/ɪˈfektɪv/', pos: 'adj.', zh: '有效的'),
  'efficient': (phonetic: '/ɪˈfɪʃnt/', pos: 'adj.', zh: '高效的'),
  'emphasize': (phonetic: '/ˈemfəsaɪz/', pos: 'v.', zh: '强调；着重'),
  'encourage': (phonetic: '/ɪnˈkɜːrɪdʒ/', pos: 'v.', zh: '鼓励；促进'),
  'essential': (phonetic: '/ɪˈsenʃl/', pos: 'adj.', zh: '必不可少的；核心的'),
  'evidence': (phonetic: '/ˈevɪdəns/', pos: 'n.', zh: '证据；依据'),
  'experience': (phonetic: '/ɪkˈspɪriəns/', pos: 'n./v.', zh: '经验；体验'),
  'expression': (phonetic: '/ɪkˈspreʃn/', pos: 'n.', zh: '表达；措辞'),
  'familiar': (phonetic: '/fəˈmɪliər/', pos: 'adj.', zh: '熟悉的'),
  'feedback': (phonetic: '/ˈfiːdbæk/', pos: 'n.', zh: '反馈'),
  'flexible': (phonetic: '/ˈfleksəbl/', pos: 'adj.', zh: '灵活的'),
  'fluency': (phonetic: '/ˈfluːənsi/', pos: 'n.', zh: '流利度；流畅'),
  'focus': (phonetic: '/ˈfoʊkəs/', pos: 'v./n.', zh: '专注；焦点'),
  'gradual': (phonetic: '/ˈɡrædʒuəl/', pos: 'adj.', zh: '渐进的；逐步的'),
  'habit': (phonetic: '/ˈhæbɪt/', pos: 'n.', zh: '习惯'),
  'highlight': (phonetic: '/ˈhaɪlaɪt/', pos: 'v./n.', zh: '突出；亮点'),
  'identify': (phonetic: '/aɪˈdentɪfaɪ/', pos: 'v.', zh: '识别；辨认'),
  'impact': (phonetic: '/ˈɪmpækt/', pos: 'n./v.', zh: '影响；冲击'),
  'improve': (phonetic: '/ɪmˈpruːv/', pos: 'v.', zh: '改善；提高'),
  'insight': (phonetic: '/ˈɪnsaɪt/', pos: 'n.', zh: '洞察；深刻理解'),
  'intensive': (phonetic: '/ɪnˈtensɪv/', pos: 'adj.', zh: '集中的；精深的'),
  'intuition': (phonetic: '/ˌɪntuˈɪʃn/', pos: 'n.', zh: '直觉；语感'),
  'listen': (phonetic: '/ˈlɪsn/', pos: 'v.', zh: '听；倾听'),
  'maintain': (phonetic: '/meɪnˈteɪn/', pos: 'v.', zh: '保持；维持'),
  'memory': (phonetic: '/ˈmeməri/', pos: 'n.', zh: '记忆；记忆力'),
  'method': (phonetic: '/ˈmeθəd/', pos: 'n.', zh: '方法；办法'),
  'momentum': (phonetic: '/moʊˈmentəm/', pos: 'n.', zh: '势头；动力'),
  'natural': (phonetic: '/ˈnætʃrəl/', pos: 'adj.', zh: '自然的；地道的'),
  'notice': (phonetic: '/ˈnoʊtɪs/', pos: 'v./n.', zh: '注意到；留意'),
  'opportunity': (phonetic: '/ˌɑːpərˈtuːnəti/', pos: 'n.', zh: '机会；时机'),
  'pattern': (phonetic: '/ˈpætərn/', pos: 'n.', zh: '模式；规律'),
  'perspective': (phonetic: '/pərˈspektɪv/', pos: 'n.', zh: '视角；观点'),
  'phrase': (phonetic: '/freɪz/', pos: 'n.', zh: '短语；词组'),
  'practice': (phonetic: '/ˈpræktɪs/', pos: 'n./v.', zh: '练习；实践'),
  'progress': (phonetic: '/ˈprɑːɡres/', pos: 'n./v.', zh: '进步；进展'),
  'pronunciation': (phonetic: '/prəˌnʌnsiˈeɪʃn/', pos: 'n.', zh: '发音'),
  'recognize': (phonetic: '/ˈrekəɡnaɪz/', pos: 'v.', zh: '认出；识别'),
  'reflect': (phonetic: '/rɪˈflekt/', pos: 'v.', zh: '反思；反映'),
  'repeat': (phonetic: '/rɪˈpiːt/', pos: 'v.', zh: '重复；复读'),
  'resilient': (phonetic: '/rɪˈzɪliənt/', pos: 'adj.', zh: '有韧性的；适应力强的'),
  'review': (phonetic: '/rɪˈvjuː/', pos: 'v./n.', zh: '复习；回顾'),
  'rhythm': (phonetic: '/ˈrɪðəm/', pos: 'n.', zh: '节奏；韵律'),
  'routine': (phonetic: '/ruːˈtiːn/', pos: 'n.', zh: '日常惯例'),
  'schedule': (phonetic: '/ˈskedʒuːl/', pos: 'n./v.', zh: '日程；安排'),
  'sentence': (phonetic: '/ˈsentəns/', pos: 'n.', zh: '句子'),
  'shadowing': (phonetic: '/ˈʃædoʊɪŋ/', pos: 'n.', zh: '影子跟读训练'),
  'sharpen': (phonetic: '/ˈʃɑːrpən/', pos: 'v.', zh: '磨砺；提升'),
  'significant': (phonetic: '/sɪɡˈnɪfɪkənt/', pos: 'adj.', zh: '显著的；重要的'),
  'strategy': (phonetic: '/ˈstrætədʒi/', pos: 'n.', zh: '策略；方案'),
  'structure': (phonetic: '/ˈstrʌktʃər/', pos: 'n.', zh: '结构；构造'),
  'subtle': (phonetic: '/ˈsʌtl/', pos: 'adj.', zh: '微妙的；细微的'),
  'sustainable': (phonetic: '/səˈsteɪnəbl/', pos: 'adj.', zh: '可持续的'),
  'technique': (phonetic: '/tekˈniːk/', pos: 'n.', zh: '技巧；技术'),
  'vocabulary': (phonetic: '/voʊˈkæbjəleri/', pos: 'n.', zh: '词汇；词汇量'),
};
