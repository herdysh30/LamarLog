import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'app/app_shell.dart';
import 'app/theme/app_colors.dart';
import 'app/theme/app_theme.dart';
import 'core/database/app_database.dart';
import 'core/l10n/app_strings.dart';
import 'core/models/pipeline_stage_config.dart';
import 'core/models/reminder_schedule_config.dart';
import 'core/motion/app_motion.dart';
import 'core/services/crash_report_service.dart';
import 'core/services/notification_service.dart';
import 'core/services/preferences_service.dart';
import 'core/services/share_intent_service.dart';
import 'core/utils/shared_job_parser.dart';
import 'features/applications/presentation/bloc/applications_bloc.dart';
import 'features/applications/presentation/pages/application_form_page.dart';
import 'features/onboarding/presentation/pages/onboarding_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Global error boundaries so uncaught framework/async errors never crash silently
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    CrashReportService.instance.recordError(
      details.exception,
      details.stack,
      source: 'flutter_framework',
    );
    debugPrint('[LamarLog FlutterError] ${details.exceptionAsString()}');
  };

  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    CrashReportService.instance.recordError(
      error,
      stack,
      source: 'platform_dispatcher',
    );
    debugPrint('[LamarLog UncaughtError] $error\n$stack');
    return true;
  };

  ErrorWidget.builder = (FlutterErrorDetails details) {
    return Material(
      color: const Color(0xFFFAF8FF),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded,
                  size: 40, color: Color(0xFFBA1A1A)),
              const SizedBox(height: 10),
              const Text(
                'Something went wrong displaying this section.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF131B2E),
                ),
              ),
              if (kDebugMode) ...[
                const SizedBox(height: 6),
                Text(
                  details.exceptionAsString(),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF464555),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  };

  final database = AppDatabase();
  PreferencesService preferences;
  try {
    preferences = await PreferencesService.create();
  } catch (e) {
    debugPrint('[LamarLog PrefsFallback] $e');
    preferences = const PreferencesService.inMemory(onboardingDone: false);
  }
  runApp(LamarLogApp(database: database, preferences: preferences));
}

class LamarLogApp extends StatefulWidget {
  const LamarLogApp({
    super.key,
    required this.database,
    this.preferences = const PreferencesService.inMemory(),
  });

  final AppDatabase database;
  final PreferencesService preferences;

  @override
  State<LamarLogApp> createState() => _LamarLogAppState();
}

class _LamarLogAppState extends State<LamarLogApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<SharedPayload>? _shareSub;
  SharedPayload? _pendingShare;
  SharedPayload? _lastHandledShare;
  DateTime? _lastHandledShareAt;

  late ThemeMode _themeMode;
  late AppColorPalette _colorPalette;
  late String _defaultCurrency;
  late String _languageCode;
  late bool _hasCompletedOnboarding;
  List<PipelineStageConfig>? _customPipelineStages;
  late ReminderScheduleConfig _reminderSchedule;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _themeMode = widget.preferences.themeMode;
    _colorPalette = widget.preferences.colorPalette;
    _defaultCurrency = widget.preferences.defaultCurrency;
    _languageCode = widget.preferences.languageCode;
    _hasCompletedOnboarding = widget.preferences.hasCompletedOnboarding;
    _customPipelineStages = widget.preferences.pipelineStages;
    _reminderSchedule = widget.preferences.reminderSchedule;
    NotificationService.instance.reminderSchedule = _reminderSchedule;
    _initShareListener();
  }

  void _initShareListener() {
    _shareSub = ShareIntentService.instance.shareStream.listen(_onShareReceived);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkInitialShare());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkInitialShare();
    }
  }

  Future<void> _checkInitialShare() async {
    final initial = await ShareIntentService.instance.getInitialShare();
    if (initial != null && mounted) {
      _onShareReceived(initial);
    }
  }

  void _onShareReceived(SharedPayload payload) {
    if (!payload.hasContent) return;
    final now = DateTime.now();
    if (_lastHandledShare == payload &&
        _lastHandledShareAt != null &&
        now.difference(_lastHandledShareAt!).inMilliseconds < 1500) {
      return;
    }
    _lastHandledShare = payload;
    _lastHandledShareAt = now;

    if (!_hasCompletedOnboarding) {
      _pendingShare = payload;
      return;
    }
    _openFormFromShare(payload);
  }

  void _openFormFromShare(SharedPayload payload) {
    final nav = _navigatorKey.currentState;
    if (nav == null) {
      _pendingShare = payload;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final pending = _pendingShare;
        if (pending != null && mounted && _navigatorKey.currentState != null) {
          _pendingShare = null;
          _openFormFromShare(pending);
        }
      });
      return;
    }

    final draft = SharedJobParser.parse(
      text: payload.text,
      subject: payload.subject,
    );
    nav.push(
      AppMotion.sharedAxisRoute<void>(
        ApplicationFormPage(
          initialDraft: draft,
          defaultCurrency: _defaultCurrency,
          returnToCallerOnCancel: true,
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shareSub?.cancel();
    super.dispose();
  }

  void _updateThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
    widget.preferences.setThemeMode(mode);
  }

  void _updateColorPalette(AppColorPalette palette) {
    setState(() => _colorPalette = palette);
    widget.preferences.setColorPalette(palette);
  }

  void _updateDefaultCurrency(String currency) {
    setState(() => _defaultCurrency = currency);
    widget.preferences.setDefaultCurrency(currency);
  }

  void _updateLanguage(String lang) {
    setState(() => _languageCode = lang);
    widget.preferences.setLanguageCode(lang);
  }

  void _completeOnboarding() {
    setState(() => _hasCompletedOnboarding = true);
    widget.preferences.setOnboardingCompleted(true);
    final pending = _pendingShare;
    if (pending != null) {
      _pendingShare = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openFormFromShare(pending);
      });
    }
  }

  void _updatePipelineStages(List<PipelineStageConfig>? stages) {
    setState(() {
      _customPipelineStages =
          stages == null ? null : List<PipelineStageConfig>.from(stages);
    });
    widget.preferences.setPipelineStages(stages);
  }

  void _updateReminderSchedule(ReminderScheduleConfig config) {
    final normalized = config.normalized();
    setState(() => _reminderSchedule = normalized);
    NotificationService.instance.reminderSchedule = normalized;
    widget.preferences.setReminderSchedule(normalized);
  }

  void _renameStageById(String stageId, String? newName) {
    final current = List<PipelineStageConfig>.from(
      _customPipelineStages ??
          PipelineStageConfig.defaults(isId: _languageCode == 'id'),
    );
    final idx = current.indexWhere((s) => s.id == stageId);
    if (idx < 0) return;

    final trimmed = newName?.trim() ?? '';
    if (trimmed.isEmpty) {
      final defMatch = PipelineStageConfig.defaults(isId: _languageCode == 'id')
          .where((s) => s.id == stageId)
          .firstOrNull;
      if (defMatch != null) {
        current[idx] = current[idx].copyWith(label: defMatch.label);
      }
    } else {
      current[idx] = current[idx].copyWith(label: trimmed);
    }
    _updatePipelineStages(current);
  }

  @override
  Widget build(BuildContext context) {
    return RepositoryProvider.value(
      value: widget.database,
      child: BlocProvider(
        create: (_) =>
            ApplicationsBloc(widget.database)..add(const LoadApplications()),
        child: AppLocaleScope(
          strings: AppStrings(
            _languageCode,
            customPipelineStages: _customPipelineStages,
            reminderSchedule: _reminderSchedule,
          ),
          child: MaterialApp(
            navigatorKey: _navigatorKey,
            title: 'LamarLog',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(_colorPalette),
            darkTheme: AppTheme.dark(_colorPalette),
            themeMode: _themeMode,
            themeAnimationDuration: AppMotion.themeSwitch,
            themeAnimationCurve: AppMotion.standardCurve,
            home: _hasCompletedOnboarding
                ? AppShell(
                    themeMode: _themeMode,
                    onThemeModeChanged: _updateThemeMode,
                    colorPalette: _colorPalette,
                    onColorPaletteChanged: _updateColorPalette,
                    defaultCurrency: _defaultCurrency,
                    onDefaultCurrencyChanged: _updateDefaultCurrency,
                    languageCode: _languageCode,
                    onLanguageChanged: _updateLanguage,
                    onRenameStage: _renameStageById,
                    onPipelineStagesChanged: _updatePipelineStages,
                    onReminderScheduleChanged: _updateReminderSchedule,
                  )
                : OnboardingPage(
                    languageCode: _languageCode,
                    onLanguageChanged: _updateLanguage,
                    onCompleted: _completeOnboarding,
                  ),
          ),
        ),
      ),
    );
  }
}
