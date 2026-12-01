import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/database/app_database.dart';
import '../../../../core/enums/application_enums.dart';
import '../../../../core/l10n/app_strings.dart';
import '../../../../core/layout/responsive.dart';
import '../../../../core/models/application_draft.dart';
import '../../../../core/motion/app_motion.dart';
import '../../../../core/services/indonesia_regions_service.dart';
import '../../../../core/services/job_url_metadata_fetcher.dart';
import '../../../../core/services/share_intent_service.dart';
import '../bloc/applications_bloc.dart';
import '../widgets/form/form_compensation_section.dart';
import '../widgets/form/form_core_section.dart';
import '../widgets/form/form_work_and_status_section.dart';

class ApplicationFormPage extends StatefulWidget {
  const ApplicationFormPage({
    super.key,
    this.existingApplication,
    this.initialStatusId,
    this.defaultCurrency = 'IDR',
    this.initialDraft,
    this.metadataFetcher,
    this.returnToCallerOnCancel = false,
    this.onReturnToCaller,
  });

  final JobApplication? existingApplication;
  final String? initialStatusId;
  final String defaultCurrency;
  final ApplicationDraft? initialDraft;
  final JobUrlMetadataFetcher? metadataFetcher;
  final bool returnToCallerOnCancel;
  final VoidCallback? onReturnToCaller;

  bool get isEditing => existingApplication != null;

  @override
  State<ApplicationFormPage> createState() => _ApplicationFormPageState();
}

class _ApplicationFormPageState extends State<ApplicationFormPage> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _companyCtrl;
  late final TextEditingController _roleCtrl;
  late final TextEditingController _locationCtrl;
  late final TextEditingController _salaryCtrl;
  late final TextEditingController _offeredSalaryCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _platformCtrl;
  late final TextEditingController _recruiterNameCtrl;
  late final TextEditingController _recruiterContactCtrl;
  final FocusNode _locationFocus = FocusNode();

  late WorkplaceType _workplaceType;
  late JobType _jobType;
  late String _statusId;
  late PriorityLevel _priority;
  late String _currency;
  late SalaryPeriod _salaryPeriod;

  bool _userEditedWorkplace = false;
  bool _userEditedJobType = false;
  bool _userEditedCurrency = false;
  bool _userEditedSalaryPeriod = false;
  bool _isEnrichingMetadata = false;
  bool _canRetryEnrichment = false;
  bool _showPrefillBanner = false;

  List<RegionSuggestion> _regionSuggestions = const [];
  bool _showRegionSuggestions = false;

  @override
  void initState() {
    super.initState();
    final app = widget.existingApplication;
    final draft = app == null ? widget.initialDraft : null;

    _companyCtrl = TextEditingController(
      text: app?.companyName ?? draft?.companyName ?? '',
    );
    _roleCtrl = TextEditingController(
      text: app?.roleTitle ?? draft?.roleTitle ?? '',
    );
    _locationCtrl = TextEditingController(
      text: app?.location ?? draft?.location ?? '',
    );
    final initialSalary = app?.expectedSalary ?? draft?.expectedSalary;
    _salaryCtrl = TextEditingController(
      text: initialSalary != null ? initialSalary.toStringAsFixed(0) : '',
    );
    _offeredSalaryCtrl = TextEditingController(
      text: app?.offeredSalary != null
          ? app!.offeredSalary!.toStringAsFixed(0)
          : '',
    );
    _urlCtrl = TextEditingController(
      text: app?.vacancyUrl ?? draft?.vacancyUrl ?? '',
    );
    _platformCtrl = TextEditingController(
      text: app?.sourcePlatform ?? draft?.sourcePlatform ?? '',
    );
    _recruiterNameCtrl = TextEditingController(
      text: app?.recruiterName ?? draft?.recruiterName ?? '',
    );
    _recruiterContactCtrl = TextEditingController(
      text: app?.recruiterContact ?? draft?.recruiterContact ?? '',
    );

    _workplaceType = app != null
        ? WorkplaceType.values.firstWhere(
            (e) => e.name == app.workplaceType,
            orElse: () => WorkplaceType.remote,
          )
        : (draft?.workplaceType ?? WorkplaceType.remote);
    _jobType = app != null
        ? JobType.values.firstWhere(
            (e) => e.name == app.jobType,
            orElse: () => JobType.fullTime,
          )
        : (draft?.jobType ?? JobType.fullTime);
    _statusId = app?.currentStatus ??
        widget.initialStatusId ??
        ApplicationStatus.wishlist.name;
    _priority = PriorityLevel.values.firstWhere(
      (e) => e.name == app?.priority,
      orElse: () => PriorityLevel.medium,
    );
    _currency = app?.currency ?? draft?.currency ?? widget.defaultCurrency;
    _salaryPeriod = app != null
        ? SalaryPeriod.values.firstWhere(
            (e) => e.name == app.salaryPeriod,
            orElse: () =>
                _currency == 'USD' ? SalaryPeriod.yearly : SalaryPeriod.monthly,
          )
        : (draft?.salaryPeriod ??
            (_currency == 'USD' ? SalaryPeriod.yearly : SalaryPeriod.monthly));

    _userEditedWorkplace = draft?.workplaceType != null;
    _userEditedJobType = draft?.jobType != null;
    _userEditedCurrency = draft?.currency != null;
    _userEditedSalaryPeriod = draft?.salaryPeriod != null;
    _showPrefillBanner = draft != null && draft.hasAnyData;

    _locationFocus.addListener(_onLocationFocusChanged);
    IndonesiaRegionsService.instance.ensureLoaded();

    if (draft != null && draft.needsUrlEnrichment && draft.vacancyUrl != null) {
      _isEnrichingMetadata = true;
      _enrichFromUrl(draft.vacancyUrl!, fromInitState: true);
    }
  }

  Future<void> _enrichFromUrl(
    String url, {
    bool fromInitState = false,
  }) async {
    if (!fromInitState) {
      setState(() {
        _isEnrichingMetadata = true;
        _canRetryEnrichment = false;
      });
    }
    final fetcher = widget.metadataFetcher ?? JobUrlMetadataFetcher.instance;
    final fetched = await fetcher.fetch(url);
    if (!mounted) return;
    setState(() {
      _isEnrichingMetadata = false;
      if (fetched != null) {
        _applyDraftMissing(fetched);
      }
      _canRetryEnrichment = _urlCtrl.text.trim().isNotEmpty &&
          (_companyCtrl.text.trim().isEmpty || _roleCtrl.text.trim().isEmpty);
    });
  }

  void _applyDraftMissing(ApplicationDraft draft) {
    if (_companyCtrl.text.trim().isEmpty &&
        (draft.companyName?.trim().isNotEmpty ?? false)) {
      _companyCtrl.text = draft.companyName!.trim();
    }
    if (_roleCtrl.text.trim().isEmpty &&
        (draft.roleTitle?.trim().isNotEmpty ?? false)) {
      _roleCtrl.text = draft.roleTitle!.trim();
    }
    if (_locationCtrl.text.trim().isEmpty &&
        (draft.location?.trim().isNotEmpty ?? false)) {
      _locationCtrl.text = draft.location!.trim();
    }
    if (_salaryCtrl.text.trim().isEmpty && draft.expectedSalary != null) {
      _salaryCtrl.text = draft.expectedSalary!.toStringAsFixed(0);
    }
    if (_platformCtrl.text.trim().isEmpty &&
        (draft.sourcePlatform?.trim().isNotEmpty ?? false)) {
      _platformCtrl.text = draft.sourcePlatform!.trim();
    }
    if (_urlCtrl.text.trim().isEmpty &&
        (draft.vacancyUrl?.trim().isNotEmpty ?? false)) {
      _urlCtrl.text = draft.vacancyUrl!.trim();
    }
    if (_recruiterNameCtrl.text.trim().isEmpty &&
        (draft.recruiterName?.trim().isNotEmpty ?? false)) {
      _recruiterNameCtrl.text = draft.recruiterName!.trim();
    }
    if (_recruiterContactCtrl.text.trim().isEmpty &&
        (draft.recruiterContact?.trim().isNotEmpty ?? false)) {
      _recruiterContactCtrl.text = draft.recruiterContact!.trim();
    }
    if (!_userEditedWorkplace && draft.workplaceType != null) {
      _workplaceType = draft.workplaceType!;
    }
    if (!_userEditedJobType && draft.jobType != null) {
      _jobType = draft.jobType!;
    }
    if (!_userEditedCurrency &&
        (draft.currency?.trim().isNotEmpty ?? false)) {
      _currency = draft.currency!.trim();
    }
    if (!_userEditedSalaryPeriod && draft.salaryPeriod != null) {
      _salaryPeriod = draft.salaryPeriod!;
    }
    if (draft.hasAnyData) {
      _showPrefillBanner = true;
    }
  }

  Future<void> _onLocationFocusChanged() async {
    if (_locationFocus.hasFocus) {
      await _updateRegionSuggestions(_locationCtrl.text);
      if (mounted) setState(() => _showRegionSuggestions = true);
    } else {
      await Future<void>.delayed(const Duration(milliseconds: 140));
      if (mounted && !_locationFocus.hasFocus) {
        setState(() => _showRegionSuggestions = false);
      }
    }
  }

  Future<void> _updateRegionSuggestions(String query) async {
    final matches =
        await IndonesiaRegionsService.instance.search(query, limit: 8);
    if (mounted) {
      setState(() {
        _regionSuggestions = matches;
        _showRegionSuggestions = _locationFocus.hasFocus && matches.isNotEmpty;
      });
    }
  }

  @override
  void dispose() {
    _locationFocus.removeListener(_onLocationFocusChanged);
    _locationFocus.dispose();
    _companyCtrl.dispose();
    _roleCtrl.dispose();
    _locationCtrl.dispose();
    _salaryCtrl.dispose();
    _offeredSalaryCtrl.dispose();
    _urlCtrl.dispose();
    _platformCtrl.dispose();
    _recruiterNameCtrl.dispose();
    _recruiterContactCtrl.dispose();
    super.dispose();
  }

  void _handleCancelOrBack() {
    Navigator.of(context).pop();
    if (widget.returnToCallerOnCancel) {
      if (widget.onReturnToCaller != null) {
        widget.onReturnToCaller!();
      } else {
        ShareIntentService.instance.returnToCallerApp();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = AppLocaleScope.of(context);
    final activeStages = s.pipelineStages;
    if (!widget.isEditing &&
        !activeStages.any((st) => st.id == _statusId) &&
        activeStages.isNotEmpty) {
      _statusId = activeStages.first.id;
    }

    return PopScope(
      canPop: !widget.returnToCallerOnCancel,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleCancelOrBack();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.isEditing ? s.editApplication : s.addApplication,
            style: theme.textTheme.titleMedium,
          ),
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: _handleCancelOrBack,
          ),
        ),
      body: ResponsiveCenter(
        maxWidth: 680,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: Responsive.pagePadding(context, bottom: 24),
            children: [
              if (_isEnrichingMetadata || _showPrefillBanner) ...[
                _ShareImportStatusBanner(
                  isEnriching: _isEnrichingMetadata,
                  canRetry: _canRetryEnrichment,
                  onRetry: () {
                    final url = _urlCtrl.text.trim();
                    if (url.isNotEmpty) _enrichFromUrl(url);
                  },
                  onDismiss: () => setState(() => _showPrefillBanner = false),
                ),
                const SizedBox(height: 12),
              ],
              FormCoreSection(
                companyCtrl: _companyCtrl,
                roleCtrl: _roleCtrl,
                locationCtrl: _locationCtrl,
                locationFocus: _locationFocus,
                regionSuggestions: _regionSuggestions,
                showRegionSuggestions: _showRegionSuggestions,
                onLocationChanged: _updateRegionSuggestions,
                onClearLocation: () {
                  _locationCtrl.clear();
                  _updateRegionSuggestions('');
                },
                onSelectRegion: (item) {
                  AppMotion.selectionHaptic();
                  _locationCtrl.text = item.displayLabel;
                  _locationCtrl.selection = TextSelection.collapsed(
                    offset: _locationCtrl.text.length,
                  );
                  setState(() => _showRegionSuggestions = false);
                  _locationFocus.unfocus();
                },
              ),
              const SizedBox(height: 14),
              FormWorkArrangementSection(
                workplaceType: _workplaceType,
                jobType: _jobType,
                onWorkplaceChanged: (v) => setState(() {
                  _userEditedWorkplace = true;
                  _workplaceType = v;
                }),
                onJobTypeChanged: (v) => setState(() {
                  _userEditedJobType = true;
                  _jobType = v;
                }),
              ),
              const SizedBox(height: 14),
              FormPipelineStatusSection(
                activeStages: activeStages,
                statusId: _statusId,
                priority: _priority,
                onStatusChanged: (v) => setState(() => _statusId = v),
                onPriorityChanged: (v) => setState(() => _priority = v),
              ),
              const SizedBox(height: 14),
              FormCompensationSection(
                salaryCtrl: _salaryCtrl,
                offeredSalaryCtrl: _offeredSalaryCtrl,
                platformCtrl: _platformCtrl,
                urlCtrl: _urlCtrl,
                recruiterNameCtrl: _recruiterNameCtrl,
                recruiterContactCtrl: _recruiterContactCtrl,
                currency: _currency,
                salaryPeriod: _salaryPeriod,
                statusId: _statusId,
                isEditing: widget.isEditing,
                onSalaryPeriodChanged: (v) => setState(() {
                  _userEditedSalaryPeriod = true;
                  _salaryPeriod = v;
                }),
                onToggleCurrency: () => setState(() {
                  _userEditedCurrency = true;
                  _currency = _currency == 'IDR' ? 'USD' : 'IDR';
                }),
                onPlatformChanged: () => setState(() {}),
                onClearPlatform: () {
                  _platformCtrl.clear();
                  setState(() {});
                },
                onSelectPlatformPreset: (preset) => setState(
                  () => _platformCtrl.text = preset,
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: Material(
        color: cs.surfaceContainerLowest,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: cs.outlineVariant.withValues(alpha: 0.45),
                width: 0.75,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: 1.0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Row(
                    children: [
                      SizedBox(
                        height: 48,
                        width: 108,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            side: BorderSide(color: cs.outlineVariant),
                          ),
                          onPressed: _handleCancelOrBack,
                          child: Text(s.cancel),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: cs.primaryContainer,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _submit,
                            icon: const Icon(
                              Icons.check_circle_outline_rounded,
                              size: 20,
                            ),
                            label: Text(
                              widget.isEditing
                                  ? s.updateApplication
                                  : s.saveApplication,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final parsedSalary = double.tryParse(
      _salaryCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''),
    );
    final parsedOffered = double.tryParse(
      _offeredSalaryCtrl.text.replaceAll(RegExp(r'[^0-9.]'), ''),
    );
    final url = _urlCtrl.text.trim().isEmpty ? null : _urlCtrl.text.trim();
    final platform =
        _platformCtrl.text.trim().isEmpty ? null : _platformCtrl.text.trim();
    final recName = _recruiterNameCtrl.text.trim().isEmpty
        ? null
        : _recruiterNameCtrl.text.trim();
    final recContact = _recruiterContactCtrl.text.trim().isEmpty
        ? null
        : _recruiterContactCtrl.text.trim();

    if (widget.isEditing) {
      context.read<ApplicationsBloc>().add(
            UpdateApplication(
              existing: widget.existingApplication!,
              companyName: _companyCtrl.text.trim(),
              roleTitle: _roleCtrl.text.trim(),
              location: _locationCtrl.text.trim(),
              workplaceType: _workplaceType,
              jobType: _jobType,
              statusId: _statusId,
              priority: _priority,
              currency: _currency,
              salaryPeriod: _salaryPeriod,
              expectedSalary: parsedSalary,
              offeredSalary: parsedOffered,
              vacancyUrl: url,
              sourcePlatform: platform,
              recruiterName: recName,
              recruiterContact: recContact,
            ),
          );
    } else {
      context.read<ApplicationsBloc>().add(
            AddApplication(
              companyName: _companyCtrl.text.trim(),
              roleTitle: _roleCtrl.text.trim(),
              location: _locationCtrl.text.trim(),
              workplaceType: _workplaceType,
              jobType: _jobType,
              statusId: _statusId,
              priority: _priority,
              currency: _currency,
              salaryPeriod: _salaryPeriod,
              expectedSalary: parsedSalary,
              offeredSalary: parsedOffered,
              vacancyUrl: url,
              sourcePlatform: platform,
              recruiterName: recName,
              recruiterContact: recContact,
            ),
          );
    }

    Navigator.of(context).pop(true);
  }
}

class _ShareImportStatusBanner extends StatelessWidget {
  const _ShareImportStatusBanner({
    required this.isEnriching,
    required this.canRetry,
    required this.onRetry,
    required this.onDismiss,
  });

  final bool isEnriching;
  final bool canRetry;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = AppLocaleScope.of(context);

    final text = isEnriching
        ? s.fetchingJobDetails
        : (canRetry ? s.fetchJobDetailsIncomplete : s.prefilledFromShareNote);

    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: cs.primary.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            if (isEnriching)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: cs.primary,
                ),
              )
            else
              Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: cs.primary,
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: cs.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (!isEnriching && canRetry)
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                onPressed: onRetry,
                child: Text(s.retryFetchJobDetails),
              ),
            if (!isEnriching)
              IconButton(
                tooltip: s.isId ? 'Tutup' : 'Close',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: onDismiss,
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
