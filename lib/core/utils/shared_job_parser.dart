import '../enums/application_enums.dart';
import '../models/application_draft.dart';

/// Offline heuristic parser that converts shared job text/links or OCR text
/// (e.g. from Glints, JobStreet, LinkedIn, Kalibrr, Dealls, or screenshots)
/// into an [ApplicationDraft].
class SharedJobParser {
  const SharedJobParser._();

  static final RegExp _urlRegex = RegExp(
    r'https?://[^\s<>"\x27]+',
    caseSensitive: false,
  );

  static final RegExp _emailRegex = RegExp(
    r'[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[a-zA-Z]{2,}',
  );

  static final RegExp _phoneRegex = RegExp(
    r'(?:\+62|62|0)8[1-9][0-9\-\s]{6,13}',
  );

  static const List<({String domain, String platform})> _platformDomains = [
    (domain: 'linkedin.com', platform: 'LinkedIn'),
    (domain: 'lnkd.in', platform: 'LinkedIn'),
    (domain: 'glints.com', platform: 'Glints'),
    (domain: 'jobstreet.', platform: 'JobStreet'),
    (domain: 'kalibrr.com', platform: 'Kalibrr'),
    (domain: 'dealls.com', platform: 'Dealls'),
    (domain: 'indeed.com', platform: 'Indeed'),
    (domain: 'kitalulus.com', platform: 'KitaLulus'),
    (domain: 'techinasia.com', platform: 'Tech in Asia'),
    (domain: 'glassdoor.com', platform: 'Glassdoor'),
    (domain: 'karir.com', platform: 'Karir'),
    (domain: 'jobsdb.com', platform: 'JobsDB'),
    (domain: 'loker.id', platform: 'Loker.id'),
  ];

  static const Set<String> _nonRoleUrlSegments = {
    'view',
    'views',
    'detail',
    'details',
    'apply',
    'search',
    'collections',
    'recommended',
    'opportunities',
    'jobs',
    'job',
    'loker',
    'lowongan',
    'lowongan-kerja',
    'id',
    'en',
    'share',
    'c',
  };

  static const List<String> _knownCities = [
    'Jakarta Raya',
    'Greater Jakarta',
    'Jabodetabek',
    'Jakarta Selatan',
    'Jakarta Pusat',
    'Jakarta Barat',
    'Jakarta Timur',
    'Jakarta Utara',
    'South Jakarta',
    'Central Jakarta',
    'West Jakarta',
    'East Jakarta',
    'North Jakarta',
    'Jakarta',
    'Bandung',
    'Surabaya',
    'Yogyakarta',
    'Tangerang Selatan',
    'South Tangerang',
    'Tangerang',
    'Bekasi',
    'Depok',
    'Bogor',
    'Semarang',
    'Medan',
    'Makassar',
    'Malang',
    'Denpasar',
    'Bali',
    'Batam',
    'Palembang',
    'Balikpapan',
    'West Java',
    'Central Java',
    'East Java',
    'North Sumatra',
    'South Sumatra',
    'South Sulawesi',
    'East Kalimantan',
    'Singapore',
    'Kuala Lumpur',
  ];

  /// Parses raw shared or OCR [text] and optional [subject] into an [ApplicationDraft].
  static ApplicationDraft parse({String? text, String? subject}) {
    final cleanText = text?.trim() ?? '';
    final cleanSubject = subject?.trim() ?? '';
    final combined = [
      if (cleanSubject.isNotEmpty) cleanSubject,
      if (cleanText.isNotEmpty) cleanText,
    ].join('\n').trim();

    if (combined.isEmpty) {
      return const ApplicationDraft();
    }

    final url = extractFirstUrl(cleanText) ?? extractFirstUrl(cleanSubject);
    final platform = detectPlatform(url, combined);

    final (roleTitle, companyName, parsedLoc, recruiterName) =
        _extractStructuredFields(
      text: cleanText,
      subject: cleanSubject,
      url: url,
    );

    final workplaceType = _detectWorkplaceType(combined);
    final jobType = _detectJobType(combined);
    final (salary, currency, salaryPeriod) = _detectSalary(combined);
    final location = parsedLoc ?? _detectLocation(combined);
    final contact = _detectContact(combined);

    return ApplicationDraft(
      companyName: _nonEmpty(companyName),
      roleTitle: _nonEmpty(roleTitle),
      location: _nonEmpty(location),
      workplaceType: workplaceType,
      jobType: jobType,
      expectedSalary: salary,
      currency: currency,
      salaryPeriod: salaryPeriod,
      vacancyUrl: _nonEmpty(url),
      sourcePlatform: _nonEmpty(platform),
      recruiterName: _nonEmpty(recruiterName),
      recruiterContact: _nonEmpty(contact),
      rawSharedText: combined,
    );
  }

  /// Extracts only job attributes (workplace, job type, salary, known-city
  /// location, contact) without attempting to infer role/company from prose.
  static ApplicationDraft parseAttributesOnly(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return const ApplicationDraft();

    final (salary, currency, salaryPeriod) = _detectSalary(trimmed);
    final loc = _detectLocation(trimmed);
    return ApplicationDraft(
      location: _isPlatformName(loc) ? null : _nonEmpty(loc),
      workplaceType: _detectWorkplaceType(trimmed),
      jobType: _detectJobType(trimmed),
      expectedSalary: salary,
      currency: currency,
      salaryPeriod: salaryPeriod,
      recruiterContact: _nonEmpty(_detectContact(trimmed)),
    );
  }

  /// Extracts the first http/https URL, trimming trailing punctuation and
  /// canonicalizing Glints `/share/<id>` URLs.
  static String? extractFirstUrl(String input) {
    final match = _urlRegex.firstMatch(input);
    if (match == null) return null;
    var url = match.group(0)!;
    while (url.isNotEmpty &&
        (url.endsWith('.') ||
            url.endsWith(',') ||
            url.endsWith(';') ||
            url.endsWith(')') ||
            url.endsWith(']') ||
            url.endsWith('"'))) {
      url = url.substring(0, url.length - 1);
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return null;
    return normalizeJobUrl(url);
  }

  /// Strips share-only tracking segments (e.g. Glints `/share/<uuid>`) so
  /// metadata fetching hits the canonical public job detail page.
  static String normalizeJobUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return url;
    if (uri.host.toLowerCase().contains('glints.com')) {
      final segs = List<String>.from(uri.pathSegments);
      final shareIdx = segs.indexOf('share');
      if (shareIdx >= 2 && segs.contains('opportunities')) {
        return uri.replace(pathSegments: segs.sublist(0, shareIdx)).toString();
      }
    }
    return url;
  }

  /// Maps a job portal URL or share text to a clean source platform name.
  static String? detectPlatform(String? url, String fullText) {
    if (url != null) {
      final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
      for (final entry in _platformDomains) {
        if (host.contains(entry.domain)) {
          return entry.platform;
        }
      }
    }

    final lower = fullText.toLowerCase();
    for (final entry in _platformDomains) {
      if (lower.contains(entry.platform.toLowerCase())) {
        return entry.platform;
      }
    }
    return null;
  }

  static (String? role, String? company, String? location, String? recruiter)
      _extractStructuredFields({
    required String text,
    required String subject,
    required String? url,
  }) {
    String? role;
    String? company;
    String? location;
    String? recruiter;
    String? postedByName;
    var postedByIsRecruiter = false;

    // 1. LinkedIn share text: "Check out this job at <Company>[ - <Location>]: <URL>"
    final linkedinAtMatch = RegExp(
      r'check out this job at\s+([^\n:]+)',
      caseSensitive: false,
    ).firstMatch(text);
    if (linkedinAtMatch != null) {
      final (parsedCo, parsedLoc) =
          _splitCompanyAndLocation(linkedinAtMatch.group(1) ?? '');
      if (parsedCo != null && !_isPlatformName(parsedCo)) {
        company = parsedCo;
      }
      if (parsedLoc != null && !_isPlatformName(parsedLoc)) {
        location ??= parsedLoc;
      }
    }

    // 2. Gather candidate lines from subject & text
    final candidates = <String>[
      if (subject.isNotEmpty) subject,
      ...text
          .split(RegExp(r'[\r\n]+'))
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty),
    ];

    final cleanedLines = <String>[];

    for (final rawLine in candidates) {
      final line = _stripBoilerplate(rawLine);
      if (line.isEmpty) continue;

      if (postedByName != null &&
          RegExp(r'^(hrd/rekruter|hrd|rekruter|recruiter)$',
                  caseSensitive: false)
              .hasMatch(line)) {
        postedByIsRecruiter = true;
        continue;
      }

      if (_isUiNoiseLine(line)) continue;

      // "Diposting oleh <Name/Company>" / "Posted by <Name/Company>"
      final postedByMatch = RegExp(
        r'^(?:diposting oleh|posted by)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(line);
      if (postedByMatch != null) {
        postedByName ??= _cleanTitleSegment(postedByMatch.group(1));
        continue;
      }

      // Glints text share: "<Company> sedang membuka lowongan <Role>!"
      final glintsOpenMatch = RegExp(
        r'^(.+?)\s+sedang membuka lowongan\s+(.+?)!?$',
        caseSensitive: false,
      ).firstMatch(line);
      if (glintsOpenMatch != null) {
        company ??= _cleanTitleSegment(glintsOpenMatch.group(1));
        role ??= _cleanTitleSegment(glintsOpenMatch.group(2));
        continue;
      }

      // Glints TapLoker PNG: "<Company> sedang Merekrut!"
      final recruitingMatch = RegExp(
        r'^(.+?)\s+sedang\s+merekrut!?$',
        caseSensitive: false,
      ).firstMatch(line);
      if (recruitingMatch != null) {
        company ??= _cleanTitleSegment(recruitingMatch.group(1));
        continue;
      }

      // Pure location line (e.g. "Jakarta Selatan, DKI Jakarta")
      if (_isPureLocationLine(line)) {
        location ??= line;
        continue;
      }

      cleanedLines.add(line);

      // Pattern A: "<Company> hiring/merekrut <Role> in/di <Location>"
      final hiringMatch = RegExp(
        r'^(.+?)\s+(?:hiring|sedang merekrut|merekrut)\s+(.+?)(?:\s+(?:in|di)\s+([^|–\-]+))?$',
        caseSensitive: false,
      ).firstMatch(line);
      if (hiringMatch != null) {
        final candCo = _cleanTitleSegment(hiringMatch.group(1));
        final candRole = _cleanTitleSegment(hiringMatch.group(2));
        final candLoc = _cleanTitleSegment(hiringMatch.group(3));
        if (candCo != null && !_isPlatformName(candCo)) {
          company ??= candCo;
        }
        role ??= candRole;
        if (candLoc != null && !_isPlatformName(candLoc)) {
          location ??= candLoc;
        }
        continue;
      }

      // Pattern B: "<Role> at/di/from <Company>[ - <Location>]"
      final atDiFromMatch = RegExp(
        r'^(.+?)\s+(?:at|di|from)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(line);
      if (atDiFromMatch != null) {
        final left = _cleanTitleSegment(atDiFromMatch.group(1));
        final rawRight = _cleanTitleSegment(atDiFromMatch.group(2));
        if (rawRight != null) {
          final (parsedCo, parsedLoc) = _splitCompanyAndLocation(rawRight);
          if (parsedLoc != null && !_isPlatformName(parsedLoc)) {
            location ??= parsedLoc;
          }
          final rightLower = parsedCo?.toLowerCase() ?? '';
          const nonCompanyPlaceholders = {'lokasi', 'kantor', 'rumah', 'tempat'};
          final rightIsPureCity =
              parsedCo != null && _looksLikeLocationOnly(parsedCo);
          if (rightIsPureCity) {
            role ??= left;
            location ??= parsedCo;
          } else if (parsedCo != null &&
              !nonCompanyPlaceholders.contains(rightLower) &&
              !_isPlatformName(parsedCo)) {
            role ??= left;
            company ??= parsedCo;
          }
        }
        continue;
      }

      // Pattern C: "<Role> - <Company> - <Location>" or "<Role> - <Company>"
      final segments = line
          .split(RegExp(r'\s+(?:\||-|–|—)\s+'))
          .map(_cleanTitleSegment)
          .whereType<String>()
          .where((seg) => !_isPlatformName(seg))
          .toList();
      if (segments.length >= 3) {
        role ??= segments[0];
        company ??= segments[1];
        if (!_isPlatformName(segments[2])) {
          location ??= segments[2];
        }
      } else if (segments.length == 2) {
        final part1 = segments[0];
        final part2 = segments[1];
        if (!_looksLikeLocationOnly(part2) && !_isPureLocationLine(part2)) {
          role ??= part1;
          company ??= part2;
        } else {
          role ??= part1;
          location ??= part2;
        }
      }
    }

    // Resolve "Diposting oleh <X>" as company (detail screenshot) vs recruiter (TapLoker HRD card)
    if (postedByName != null) {
      if (company == null && !postedByIsRecruiter) {
        company = postedByName;
      } else {
        recruiter ??= postedByName;
      }
    }

    // 3. Fallback: pick first clean title line (e.g. "Android Developer")
    if (role == null) {
      for (final line in cleanedLines) {
        if (company != null && line.toLowerCase() == company.toLowerCase()) {
          continue;
        }
        if (recruiter != null &&
            line.toLowerCase() == recruiter.toLowerCase()) {
          continue;
        }
        if (line.length <= 80 && !_looksLikeSentenceBody(line)) {
          role = _cleanTitleSegment(line);
          break;
        }
      }
    }

    // 4. Fallback: derive role from URL slug (only meaningful multi-word hyphenated slugs)
    if (role == null && url != null) {
      role = _roleFromUrlSlug(url);
    }

    return (role, company, location, recruiter);
  }

  static String _stripBoilerplate(String line) {
    var s = line.replaceAll(_urlRegex, ' ').trim();
    const prefixes = [
      r'^check out this job on\s+[a-z0-9.\s]+:\s*',
      r'^check out this job at\s+[^:]+:\s*',
      r'^check out this job:\s*',
      r'^i found this job\s+(?:for you\s+)?on\s+[a-z0-9.\s]+(?::|\s*$)',
      r'^lihat lowongan ini di\s+[a-z0-9.\s]+(?::|\s*$)',
      r'^lowongan kerja\s*[:\-]?\s*',
      r'^lowongan\s+(?=.+?\s+(?:di|at)\s+)',
    ];
    for (final p in prefixes) {
      s = s.replaceFirst(RegExp(p, caseSensitive: false), '').trim();
    }

    const suffixes = [
      r'\s*[\|\-–—]\s*linkedin(?:\s+jobs)?\s*$',
      r'\s*[\|\-–—]\s*glints(?:\s+indonesia)?\s*$',
      r'\s*[\|\-–—]\s*jobstreet(?:\s+indonesia)?\s*$',
      r'\s*[\|\-–—]\s*kalibrr\s*$',
      r'\s*[\|\-–—]\s*dealls\s*$',
      r'\s*[\|\-–—]\s*indeed(?:\s+jobs)?\s*$',
      r'\s*[\|\-–—]\s*kitalulus\s*$',
      r'\s*[\|\-–—]\s*tech in asia\s*$',
    ];
    for (final suf in suffixes) {
      s = s.replaceFirst(RegExp(suf, caseSensitive: false), '').trim();
    }
    return _cleanTitleSegment(s) ?? '';
  }

  static bool _isPlatformName(String? value) {
    if (value == null) return false;
    final lower = value
        .trim()
        .replaceAll(RegExp(r'[.,!?;:]+$'), '')
        .trim()
        .toLowerCase();
    if (lower.isEmpty) return false;
    const names = {
      'linkedin',
      'linkedin jobs',
      'glints',
      'glints indonesia',
      'jobstreet',
      'jobstreet indonesia',
      'kalibrr',
      'dealls',
      'indeed',
      'indeed jobs',
      'kitalulus',
      'tech in asia',
      'glassdoor',
      'karir',
      'jobsdb',
      'loker.id',
    };
    if (names.contains(lower)) return true;
    return lower == 'linkedin.com' ||
        lower.startsWith('linkedin ') ||
        lower.endsWith(' linkedin');
  }

  static (String? company, String? location) _splitCompanyAndLocation(
    String raw,
  ) {
    var right = _stripBoilerplate(raw);
    if (right.isEmpty) return (null, null);

    String? loc;
    final locSplit = RegExp(
      r'^(.+?)\s+(?:in|di)\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(right);
    if (locSplit != null) {
      right = _cleanTitleSegment(locSplit.group(1)) ?? '';
      final candLoc = _cleanTitleSegment(locSplit.group(2));
      if (candLoc != null && !_isPlatformName(candLoc)) {
        loc = candLoc;
      }
    } else {
      // Split "<Company> - <Location>" (e.g. "Ruang Partners - Jakarta Raya, Indonesia", "eBricks Inc - Lembang")
      final dashSplit =
          RegExp(r'^(.+?)\s+(?:-|–|—)\s+(.+)$').firstMatch(right);
      if (dashSplit != null) {
        final leftPart = _cleanTitleSegment(dashSplit.group(1));
        final rightPart = _cleanTitleSegment(dashSplit.group(2));
        if (leftPart != null &&
            rightPart != null &&
            !_isPlatformName(rightPart) &&
            rightPart.length <= 60 &&
            rightPart.split(RegExp(r'\s+')).length <= 6 &&
            !_looksLikeNonLocationSuffix(rightPart)) {
          right = leftPart;
          loc = rightPart;
        }
      }
    }

    if (loc == null) {
      final commaIdx = right.lastIndexOf(',');
      if (commaIdx > 0) {
        final tail = right.substring(commaIdx + 1).trim();
        if (_looksLikeLocationOnly(tail)) {
          loc = tail;
          right = _cleanTitleSegment(right.substring(0, commaIdx)) ?? '';
        }
      }
    }

    final cleanCompany = _cleanTitleSegment(right);
    return (
      _isPlatformName(cleanCompany) ? null : cleanCompany,
      _isPlatformName(loc) ? null : loc,
    );
  }

  static bool _looksLikeNonLocationSuffix(String value) {
    final lower = value.trim().toLowerCase();
    const nonLocationTokens = {
      'full-time',
      'full time',
      'penuh waktu',
      'contract',
      'kontrak',
      'pkwt',
      'internship',
      'intern',
      'magang',
      'part-time',
      'part time',
      'paruh waktu',
      'freelance',
      'hybrid',
      'onsite',
      'on-site',
      'wfo',
      'wfh',
      'team',
      'division',
      'divisi',
      'department',
      'dept',
      'unit',
      'group',
      'holding',
      'branch',
      'hq',
      'inc',
      'ltd',
      'tbk',
      'pt',
      'cv',
    };
    if (nonLocationTokens.contains(lower)) return true;
    return RegExp(r'^\d+$').hasMatch(lower);
  }

  static bool _isUiNoiseLine(String line) {
    final trimmed = line.trim();
    final lower = trimmed.toLowerCase();
    const exactNoise = {
      '[info loker menarik]',
      'info loker menarik',
      'glints',
      'taploker',
      'glints taploker',
      'deskripsi pekerjaan',
      'job description',
      'minimum qualifications',
      'kualifikasi minimum',
      'requirements:',
      'requirements',
      'benefit kerja',
      'perusahaan premium',
      'hrd/rekruter',
      'lamar sekarang',
      'apply now',
      'easy apply',
      'chat untuk melamar',
      'lihat semua',
      'skills yang diperlukan',
      'simpan',
      'bagikan',
    };
    if (exactNoise.contains(lower)) return true;

    const noiseSubstrings = [
      'daftar dan chat langsung dengan hrd',
      'nemu loker ini, siapa tau',
      'cocok. scan untuk cek loker',
      '#cepatdapatkerja',
      'full time, penempatan di',
      'hrd dilarang memungut biaya',
      'lapor jika terjadi',
      'uang transport',
      'bpjs tenaga kerja',
      'bpjs kesehatan',
      'tunjangan hari raya',
      'acara kantor',
    ];
    for (final sub in noiseSubstrings) {
      if (lower.contains(sub)) return true;
    }

    // Bullet-separated metadata chips (e.g. "3-5 thn · S1 · Kontrak · Di Lokasi",
    // "Perusahaan Premium · Online 1 jam lalu") or bulleted requirements.
    if (trimmed.contains('·') ||
        trimmed.contains('•') ||
        trimmed.startsWith('•') ||
        trimmed.startsWith('▪')) {
      return true;
    }

    // Experience/degree/workplace summary even when OCR omits middle dots
    if (RegExp(
      r'\b\d+\s*-\s*\d+\s*(thn|tahun|yrs?|years?)\b',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return true;
    }
    if (RegExp(
      r'\b(di lokasi|di kantor)\s*$',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return true;
    }
    if (RegExp(
      r'^online\s+\d+\s+(menit|jam|hari|minggu)\s+lalu$',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return true;
    }

    // 1–2 uppercase avatar initials (e.g. "JN") or phone status bar icons
    if (RegExp(r'^[A-Z]{1,2}$').hasMatch(trimmed)) return true;
    if (RegExp(
      r'^(\d{1,2}:\d{2}|\d{1,3}%?|\d+(?:[.,]\d+)?\s*(?:kb|mb|b)/[ds]|4G|5G|LTE|Wi-?Fi)$',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      return true;
    }
    return false;
  }

  static bool _looksLikeSentenceBody(String line) {
    final wordCount = line.split(RegExp(r'\s+')).length;
    return wordCount >= 10 || line.endsWith('...') || line.contains('. ');
  }

  static bool _isPureLocationLine(String line) {
    if (line.length > 60) return false;
    final lower = line.toLowerCase();
    if (lower.contains('lowongan') ||
        lower.contains('hiring') ||
        lower.contains('merekrut')) {
      return false;
    }
    if (_looksLikeLocationOnly(line)) return true;

    // Matches "<City>, <Province>" e.g. "Jakarta Selatan, DKI Jakarta"
    final parts = line.split(',');
    if (parts.length == 2) {
      final first = parts[0].trim();
      final second = parts[1].trim();
      if (_looksLikeLocationOnly(first) &&
          second.isNotEmpty &&
          second.split(RegExp(r'\s+')).length <= 3) {
        return true;
      }
    }
    return false;
  }

  static String? _cleanTitleSegment(String? value) {
    if (value == null) return null;
    final cleaned =
        value.trim().replaceAll(RegExp(r'^[:\-–—|\s]+|[:\-–—|\s]+$'), '');
    return cleaned.isEmpty ? null : cleaned;
  }

  static bool _looksLikeLocationOnly(String text) {
    var lower = text.trim().toLowerCase();
    if (lower.isEmpty || _isPlatformName(lower)) return false;

    const areaPrefixes = [
      'area ',
      'wilayah ',
      'greater ',
      'kota ',
      'kabupaten ',
      'kab. ',
      'provinsi ',
    ];
    for (final prefix in areaPrefixes) {
      if (lower.startsWith(prefix)) {
        lower = lower.substring(prefix.length).trim();
        break;
      }
    }

    if (_knownCities.any((c) => lower == c.toLowerCase())) return true;
    const regions = {
      'indonesia',
      'remote',
      'dki jakarta',
      'jawa barat',
      'jawa tengah',
      'jawa timur',
      'banten',
      'di yogyakarta',
      'sumatera utara',
      'sumatera selatan',
      'kalimantan timur',
      'sulawesi selatan',
      'west java',
      'central java',
      'east java',
      'north sumatra',
      'south sumatra',
      'south sulawesi',
      'east kalimantan',
    };
    return regions.contains(lower);
  }

  static String? _roleFromUrlSlug(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;

    bool isValidRoleSlug(String seg) {
      final lower = seg.toLowerCase();
      if (_nonRoleUrlSegments.contains(lower)) return false;
      if (RegExp(r'^[0-9a-f\-]{8,}$', caseSensitive: false).hasMatch(seg)) {
        return false;
      }
      if (RegExp(r'^\d+$').hasMatch(seg)) return false;
      // Require hyphenated multi-word slug (e.g. "android-developer")
      final words = seg
          .replaceFirst(RegExp(r'-\d{4,}$'), '')
          .split('-')
          .where((w) => w.isNotEmpty && !RegExp(r'^\d+$').hasMatch(w))
          .toList();
      return words.length >= 2;
    }

    String? slug;
    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i].toLowerCase();
      if ((seg == 'jobs' || seg == 'job') && i + 1 < segments.length) {
        final next = segments[i + 1];
        if (isValidRoleSlug(next)) {
          slug = next;
          break;
        }
      }
    }
    slug ??= segments.firstWhere(isValidRoleSlug, orElse: () => '');
    if (slug.isEmpty) return null;

    slug = slug.replaceFirst(RegExp(r'-\d{4,}$'), '');
    final words = slug
        .split('-')
        .where((w) => w.isNotEmpty && !RegExp(r'^\d+$').hasMatch(w))
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .toList();
    if (words.isEmpty) return null;
    return words.join(' ');
  }

  static WorkplaceType? _detectWorkplaceType(String text) {
    final lower = text.toLowerCase();
    if (RegExp(
            r'\b(remote|wfh|work from home|work from anywhere|kerja dari rumah)\b')
        .hasMatch(lower)) {
      return WorkplaceType.remote;
    }
    if (RegExp(r'\bhybrid\b').hasMatch(lower)) {
      return WorkplaceType.hybrid;
    }
    if (RegExp(
            r'\b(on-?site|onsite|wfo|work from office|di lokasi|di kantor|kerja di kantor)\b')
        .hasMatch(lower)) {
      return WorkplaceType.onsite;
    }
    return null;
  }

  static JobType? _detectJobType(String text) {
    final lower = text.toLowerCase();
    if (RegExp(r'\b(internship|intern|magang|pkl)\b').hasMatch(lower)) {
      return JobType.internship;
    }
    if (RegExp(r'\bfreelance\b').hasMatch(lower)) {
      return JobType.freelance;
    }
    if (RegExp(r'\b(part-?time|paruh waktu)\b').hasMatch(lower)) {
      return JobType.partTime;
    }
    if (RegExp(r'\b(contract|kontrak|pkwt)\b').hasMatch(lower)) {
      return JobType.contract;
    }
    if (RegExp(r'\b(full-?time|full time|penuh waktu)\b').hasMatch(lower)) {
      return JobType.fullTime;
    }
    return null;
  }

  static (double? salary, String? currency, SalaryPeriod? period) _detectSalary(
    String text,
  ) {
    final isYearly = RegExp(
      r'(/yr|/year|per\s+year|annually|per\s+tahun|/tahun)',
      caseSensitive: false,
    ).hasMatch(text);

    // IDR shorthand: e.g. "Rp 10 jt", "IDR 8.5 juta", "Rp12-15 juta"
    final idrShort = RegExp(
      r'(?:rp\.?|idr)\s*([0-9]+(?:[.,][0-9]+)?)\s*(?:-\s*[0-9]+(?:[.,][0-9]+)?\s*)?(?:jt|juta)\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (idrShort != null) {
      final numVal = double.tryParse(idrShort.group(1)!.replaceAll(',', '.'));
      if (numVal != null && numVal > 0) {
        return (
          numVal * 1000000,
          'IDR',
          isYearly ? SalaryPeriod.yearly : SalaryPeriod.monthly,
        );
      }
    }

    // IDR full digits: e.g. "Rp 10.000.000" or "IDR 15,000,000"
    final idrFull = RegExp(
      r'(?:rp\.?|idr)\s*([0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]{6,})',
      caseSensitive: false,
    ).firstMatch(text);
    if (idrFull != null) {
      final digits = idrFull.group(1)!.replaceAll(RegExp(r'[.,]'), '');
      final numVal = double.tryParse(digits);
      if (numVal != null && numVal >= 100000) {
        return (
          numVal,
          'IDR',
          isYearly ? SalaryPeriod.yearly : SalaryPeriod.monthly,
        );
      }
    }

    // USD: e.g. "$5,000" or "USD 120,000"
    final usdMatch = RegExp(
      r'(?:\$|usd\s*)([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{3,6})(?:\s*k)?\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (usdMatch != null) {
      final fullMatch = usdMatch.group(0)!.toLowerCase();
      final digits = usdMatch.group(1)!.replaceAll(',', '');
      var numVal = double.tryParse(digits);
      if (numVal != null && numVal > 0) {
        if (fullMatch.endsWith('k') && numVal < 1000) {
          numVal *= 1000;
        }
        final period = isYearly || numVal >= 20000
            ? SalaryPeriod.yearly
            : SalaryPeriod.monthly;
        return (numVal, 'USD', period);
      }
    }

    return (null, null, null);
  }

  static String? _detectLocation(String text) {
    for (final rawLine in text.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (_isPureLocationLine(line)) return line;
    }

    final lower = text.toLowerCase();
    for (final city in _knownCities) {
      if (RegExp(r'\b' + RegExp.escape(city.toLowerCase()) + r'\b')
          .hasMatch(lower)) {
        return city;
      }
    }
    return null;
  }

  static String? _detectContact(String text) {
    final email = _emailRegex.firstMatch(text)?.group(0);
    if (email != null) return email;
    final phone = _phoneRegex.firstMatch(text)?.group(0);
    if (phone != null) return phone.replaceAll(RegExp(r'\s+'), '');
    return null;
  }

  static String? _nonEmpty(String? s) {
    final trimmed = s?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}
