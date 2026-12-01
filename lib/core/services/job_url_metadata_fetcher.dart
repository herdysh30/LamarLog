import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../enums/application_enums.dart';
import '../models/application_draft.dart';
import '../utils/shared_job_parser.dart';

/// Best-effort lightweight HTTP fetcher that extracts public Schema.org
/// `JobPosting` JSON-LD and OpenGraph meta tags from a shared job URL.
class JobUrlMetadataFetcher {
  const JobUrlMetadataFetcher({
    this.timeout = const Duration(seconds: 8),
    this.maxBytes = 512 * 1024,
  });

  static const JobUrlMetadataFetcher instance = JobUrlMetadataFetcher();

  static const List<String> _userAgents = [
    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
  ];

  final Duration timeout;
  final int maxBytes;

  Future<ApplicationDraft?> fetch(String url) async {
    final normalizedUrl = SharedJobParser.normalizeJobUrl(url);
    final uri = Uri.tryParse(normalizedUrl.trim());
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      return null;
    }

    for (var attempt = 0; attempt < _userAgents.length; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      final result = await _fetchOnce(
        uri,
        url: normalizedUrl,
        userAgent: _userAgents[attempt],
      );
      if (result != null) return result;
    }
    return null;
  }

  Future<ApplicationDraft?> _fetchOnce(
    Uri uri, {
    required String url,
    required String userAgent,
  }) async {
    HttpClient? client;
    try {
      client = HttpClient()..connectionTimeout = timeout;
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(
        HttpHeaders.acceptHeader,
        'text/html,application/xhtml+xml;q=0.9,*/*;q=0.8',
      );
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'id-ID,id;q=0.9,en;q=0.8');

      final res = await req.close().timeout(timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }

      final bytes = <int>[];
      await for (final chunk in res.timeout(timeout)) {
        final remaining = maxBytes - bytes.length;
        if (remaining <= 0) break;
        if (chunk.length <= remaining) {
          bytes.addAll(chunk);
        } else {
          bytes.addAll(chunk.take(remaining));
          break;
        }
      }

      if (bytes.isEmpty) return null;
      final html = utf8.decode(bytes, allowMalformed: true);
      final parsed = parseHtml(html, url: url);
      return parsed.hasAnyData ? parsed : null;
    } catch (_) {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  /// Pure HTML parser for extracting job metadata from JSON-LD and meta tags.
  static ApplicationDraft parseHtml(String html, {required String url}) {
    final jsonLdDraft = _parseJsonLdJobPosting(html, url: url);

    final rawTitle = _extractMetaContent(html, 'og:title') ??
        _extractMetaContent(html, 'twitter:title') ??
        _extractTitleTag(html);
    final ogTitle = _isBotChallengeTitle(rawTitle) ? null : rawTitle;
    final ogDesc = _extractMetaContent(html, 'og:description') ??
        _extractMetaContent(html, 'description');

    if (ogTitle == null && ogDesc == null && !jsonLdDraft.hasAnyData) {
      return const ApplicationDraft();
    }

    final titleDraft = SharedJobParser.parse(
      subject: ogTitle,
      text: url,
    );
    final descAttributes = ogDesc != null && ogDesc.isNotEmpty
        ? SharedJobParser.parseAttributesOnly(ogDesc)
        : const ApplicationDraft();

    return jsonLdDraft.mergeMissing(titleDraft).mergeMissing(descAttributes);
  }

  static bool _isBotChallengeTitle(String? title) {
    if (title == null) return false;
    final lower = title.toLowerCase();
    const blockedMarkers = [
      'just a moment',
      'attention required',
      'access denied',
      'security verification',
      'cloudflare',
      '403 forbidden',
      '429 too many requests',
      'verify you are human',
      'sign in',
      'log in',
    ];
    return blockedMarkers.any(lower.contains);
  }

  static ApplicationDraft _parseJsonLdJobPosting(
    String html, {
    required String url,
  }) {
    final scriptRegex = RegExp(
      r'<script[^>]*type=["\x27]application/ld\+json["\x27][^>]*>([\s\S]*?)</script>',
      caseSensitive: false,
    );

    for (final match in scriptRegex.allMatches(html)) {
      final rawJson = match.group(1)?.trim();
      if (rawJson == null || rawJson.isEmpty) continue;
      try {
        final decoded = jsonDecode(rawJson);
        final posting = _findJobPostingNode(decoded);
        if (posting == null) continue;

        final role = _decodeHtmlEntities(posting['title'] as String?);
        final company = _extractOrgName(posting['hiringOrganization']);
        final location = _extractJobLocation(posting['jobLocation']);
        final workplace = _mapJobLocationType(posting['jobLocationType']);
        final jobType = _mapEmploymentType(posting['employmentType']);
        final (salary, currency, period) =
            _extractBaseSalary(posting['baseSalary']);

        return ApplicationDraft(
          companyName: _nonEmpty(company),
          roleTitle: _nonEmpty(role),
          location: _nonEmpty(location),
          workplaceType: workplace,
          jobType: jobType,
          expectedSalary: salary,
          currency: currency,
          salaryPeriod: period,
          vacancyUrl: url,
          sourcePlatform: SharedJobParser.detectPlatform(url, ''),
        );
      } catch (_) {
        continue;
      }
    }
    return const ApplicationDraft();
  }

  static Map<String, dynamic>? _findJobPostingNode(dynamic node) {
    if (node is Map<String, dynamic>) {
      final type = node['@type'];
      if (_isJobPostingType(type)) return node;
      final graph = node['@graph'];
      if (graph != null) {
        final found = _findJobPostingNode(graph);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final item in node) {
        final found = _findJobPostingNode(item);
        if (found != null) return found;
      }
    }
    return null;
  }

  static bool _isJobPostingType(dynamic type) {
    if (type is String) return type.toLowerCase() == 'jobposting';
    if (type is List) {
      return type.any((e) => e is String && e.toLowerCase() == 'jobposting');
    }
    return false;
  }

  static String? _extractOrgName(dynamic org) {
    if (org is Map<String, dynamic>) {
      return _decodeHtmlEntities(org['name'] as String?);
    }
    if (org is String) return _decodeHtmlEntities(org);
    return null;
  }

  static String? _extractJobLocation(dynamic loc) {
    dynamic target = loc;
    if (target is List && target.isNotEmpty) target = target.first;
    if (target is! Map<String, dynamic>) return null;

    final address = target['address'];
    if (address is Map<String, dynamic>) {
      final locality = _decodeHtmlEntities(address['addressLocality'] as String?);
      final region = _decodeHtmlEntities(address['addressRegion'] as String?);
      final parts = [
        if (locality != null && locality.isNotEmpty) locality,
        if (region != null &&
            region.isNotEmpty &&
            region.toLowerCase() != locality?.toLowerCase())
          region,
      ];
      if (parts.isNotEmpty) return parts.join(', ');
    } else if (address is String) {
      return _decodeHtmlEntities(address);
    }
    return _decodeHtmlEntities(target['name'] as String?);
  }

  static WorkplaceType? _mapJobLocationType(dynamic val) {
    final s = val?.toString().toUpperCase() ?? '';
    if (s.contains('TELECOMMUTE') || s.contains('REMOTE')) {
      return WorkplaceType.remote;
    }
    return null;
  }

  static JobType? _mapEmploymentType(dynamic val) {
    final raw = val is List ? val.join(' ') : (val?.toString() ?? '');
    final upper = raw.toUpperCase();
    if (upper.contains('INTERN')) return JobType.internship;
    if (upper.contains('FREELANCE')) return JobType.freelance;
    if (upper.contains('PART_TIME') || upper.contains('PART-TIME')) {
      return JobType.partTime;
    }
    if (upper.contains('CONTRACT') || upper.contains('TEMPORARY')) {
      return JobType.contract;
    }
    if (upper.contains('FULL_TIME') || upper.contains('FULL-TIME')) {
      return JobType.fullTime;
    }
    return null;
  }

  static (double? salary, String? currency, SalaryPeriod? period)
      _extractBaseSalary(dynamic baseSalary) {
    if (baseSalary is! Map<String, dynamic>) return (null, null, null);
    final rawCurr = baseSalary['currency']?.toString().toUpperCase();
    final currency = (rawCurr == 'IDR' || rawCurr == 'USD') ? rawCurr : null;

    final value = baseSalary['value'];
    double? amount;
    SalaryPeriod? period;
    if (value is Map<String, dynamic>) {
      amount = (value['value'] as num?)?.toDouble() ??
          (value['minValue'] as num?)?.toDouble() ??
          (value['maxValue'] as num?)?.toDouble();
      final unit = value['unitText']?.toString().toUpperCase() ?? '';
      if (unit.contains('YEAR')) {
        period = SalaryPeriod.yearly;
      } else if (unit.contains('MONTH')) {
        period = SalaryPeriod.monthly;
      }
    } else if (value is num) {
      amount = value.toDouble();
    }

    return (amount, currency, period);
  }

  static String? _extractMetaContent(String html, String key) {
    final escaped = RegExp.escape(key);
    final patterns = [
      RegExp(
        '<meta[^>]+(?:property|name)=["\x27]$escaped["\x27][^>]+content=["\x27]([^"\x27]*)["\x27]',
        caseSensitive: false,
      ),
      RegExp(
        '<meta[^>]+content=["\x27]([^"\x27]*)["\x27][^>]+(?:property|name)=["\x27]$escaped["\x27]',
        caseSensitive: false,
      ),
    ];
    for (final p in patterns) {
      final match = p.firstMatch(html);
      if (match != null) {
        final decoded = _decodeHtmlEntities(match.group(1));
        if (decoded != null && decoded.isNotEmpty) return decoded;
      }
    }
    return null;
  }

  static String? _extractTitleTag(String html) {
    final match = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    return _decodeHtmlEntities(match?.group(1));
  }

  static String? _decodeHtmlEntities(String? input) {
    if (input == null) return null;
    var out = input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
    out = out.replaceAllMapped(
      RegExp(r'&#(\d+);'),
      (m) => String.fromCharCode(int.parse(m.group(1)!)),
    );
    out = out.trim().replaceAll(RegExp(r'\s+'), ' ');
    return out.isEmpty ? null : out;
  }

  static String? _nonEmpty(String? s) {
    final trimmed = s?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
