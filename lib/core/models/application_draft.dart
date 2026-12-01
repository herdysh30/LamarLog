import 'package:equatable/equatable.dart';

import '../enums/application_enums.dart';

/// Immutable pre-fill payload extracted from a shared job link/text or URL
/// metadata fetch.
class ApplicationDraft extends Equatable {
  const ApplicationDraft({
    this.companyName,
    this.roleTitle,
    this.location,
    this.workplaceType,
    this.jobType,
    this.expectedSalary,
    this.currency,
    this.salaryPeriod,
    this.vacancyUrl,
    this.sourcePlatform,
    this.recruiterName,
    this.recruiterContact,
    this.rawSharedText,
  });

  final String? companyName;
  final String? roleTitle;
  final String? location;
  final WorkplaceType? workplaceType;
  final JobType? jobType;
  final double? expectedSalary;
  final String? currency;
  final SalaryPeriod? salaryPeriod;
  final String? vacancyUrl;
  final String? sourcePlatform;
  final String? recruiterName;
  final String? recruiterContact;
  final String? rawSharedText;

  static bool _hasText(String? v) => v != null && v.trim().isNotEmpty;

  bool get hasAnyData =>
      _hasText(companyName) ||
      _hasText(roleTitle) ||
      _hasText(location) ||
      workplaceType != null ||
      jobType != null ||
      expectedSalary != null ||
      _hasText(currency) ||
      salaryPeriod != null ||
      _hasText(vacancyUrl) ||
      _hasText(sourcePlatform) ||
      _hasText(recruiterName) ||
      _hasText(recruiterContact);

  /// Whether a URL is present and key descriptive fields are still missing.
  bool get needsUrlEnrichment =>
      _hasText(vacancyUrl) &&
      (!_hasText(companyName) || !_hasText(roleTitle) || !_hasText(location));

  /// Fills only fields that are currently null/blank using values from [other].
  ApplicationDraft mergeMissing(ApplicationDraft other) {
    String? pickStr(String? primary, String? fallback) => _hasText(primary)
        ? primary!.trim()
        : (_hasText(fallback) ? fallback!.trim() : null);

    return ApplicationDraft(
      companyName: pickStr(companyName, other.companyName),
      roleTitle: pickStr(roleTitle, other.roleTitle),
      location: pickStr(location, other.location),
      workplaceType: workplaceType ?? other.workplaceType,
      jobType: jobType ?? other.jobType,
      expectedSalary: expectedSalary ?? other.expectedSalary,
      currency: pickStr(currency, other.currency),
      salaryPeriod: salaryPeriod ?? other.salaryPeriod,
      vacancyUrl: pickStr(vacancyUrl, other.vacancyUrl),
      sourcePlatform: pickStr(sourcePlatform, other.sourcePlatform),
      recruiterName: pickStr(recruiterName, other.recruiterName),
      recruiterContact: pickStr(recruiterContact, other.recruiterContact),
      rawSharedText: pickStr(rawSharedText, other.rawSharedText),
    );
  }

  @override
  List<Object?> get props => [
        companyName,
        roleTitle,
        location,
        workplaceType,
        jobType,
        expectedSalary,
        currency,
        salaryPeriod,
        vacancyUrl,
        sourcePlatform,
        recruiterName,
        recruiterContact,
        rawSharedText,
      ];
}
