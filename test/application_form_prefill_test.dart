import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lamarlog/app/theme/app_colors.dart';
import 'package:lamarlog/app/theme/app_theme.dart';
import 'package:lamarlog/core/database/app_database.dart';
import 'package:lamarlog/core/enums/application_enums.dart';
import 'package:lamarlog/core/l10n/app_strings.dart';
import 'package:lamarlog/core/models/application_draft.dart';
import 'package:lamarlog/core/services/job_url_metadata_fetcher.dart';
import 'package:lamarlog/features/applications/presentation/bloc/applications_bloc.dart';
import 'package:lamarlog/features/applications/presentation/pages/application_form_page.dart';

class _FakeMetadataFetcher extends JobUrlMetadataFetcher {
  _FakeMetadataFetcher(this.completer);

  final Completer<ApplicationDraft?> completer;

  @override
  Future<ApplicationDraft?> fetch(String url) => completer.future;
}

class _SequenceMetadataFetcher extends JobUrlMetadataFetcher {
  _SequenceMetadataFetcher(this.responses);

  final List<ApplicationDraft?> responses;
  int calls = 0;

  @override
  Future<ApplicationDraft?> fetch(String url) async {
    final idx = calls++;
    if (idx < responses.length) return responses[idx];
    return null;
  }
}

Widget _wrapForm({
  required AppDatabase db,
  required ApplicationDraft draft,
  JobUrlMetadataFetcher? fetcher,
  Brightness brightness = Brightness.light,
  String languageCode = 'id',
}) {
  return RepositoryProvider.value(
    value: db,
    child: BlocProvider(
      create: (_) => ApplicationsBloc(db),
      child: AppLocaleScope(
        strings: AppStrings(languageCode),
        child: MaterialApp(
          theme: AppTheme.light(AppColorPalette.indigo),
          darkTheme: AppTheme.dark(AppColorPalette.indigo),
          themeMode:
              brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          home: ApplicationFormPage(
            initialDraft: draft,
            metadataFetcher: fetcher,
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  Future<void> verifyPrefillAt360dp(
    WidgetTester tester,
    Brightness brightness,
  ) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const draft = ApplicationDraft(
      companyName: 'PT Nusantara Digital',
      roleTitle: 'Flutter Intern',
      location: 'Jakarta Selatan',
      workplaceType: WorkplaceType.hybrid,
      jobType: JobType.internship,
      expectedSalary: 4500000,
      currency: 'IDR',
      salaryPeriod: SalaryPeriod.monthly,
      sourcePlatform: 'Glints',
      vacancyUrl: 'https://glints.com/id/opportunities/jobs/flutter-intern/1',
    );

    await tester.pumpWidget(
      _wrapForm(db: db, draft: draft, brightness: brightness),
    );
    await tester.pumpAndSettle();

    expect(find.text('PT Nusantara Digital'), findsOneWidget);
    expect(find.text('Flutter Intern'), findsOneWidget);
    expect(find.text('Jakarta Selatan'), findsOneWidget);
    expect(
      find.text(const AppStrings('id').prefilledFromShareNote),
      findsOneWidget,
    );

    // Scroll down to Compensation & Source section (below 640dp fold)
    await tester.scrollUntilVisible(
      find.text('https://glints.com/id/opportunities/jobs/flutter-intern/1'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Glints'), findsWidgets);
    expect(
      find.text('https://glints.com/id/opportunities/jobs/flutter-intern/1'),
      findsOneWidget,
    );
  }

  testWidgets('pre-fills ApplicationFormPage from ApplicationDraft at 360dp Light',
      (tester) async {
    await verifyPrefillAt360dp(tester, Brightness.light);
  });

  testWidgets('pre-fills ApplicationFormPage from ApplicationDraft at 360dp Dark',
      (tester) async {
    await verifyPrefillAt360dp(tester, Brightness.dark);
  });

  testWidgets('async URL enrichment fills missing fields without overwriting user input',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final completer = Completer<ApplicationDraft?>();
    const initialDraft = ApplicationDraft(
      companyName: 'PT Awal',
      vacancyUrl: 'https://www.linkedin.com/jobs/view/123456',
      sourcePlatform: 'LinkedIn',
    );

    await tester.pumpWidget(
      _wrapForm(
        db: db,
        draft: initialDraft,
        fetcher: _FakeMetadataFetcher(completer),
        languageCode: 'en',
      ),
    );
    await tester.pump();

    expect(
      find.text(const AppStrings('en').fetchingJobDetails),
      findsOneWidget,
    );

    // User types a custom Role before metadata finishes loading.
    await tester.enterText(
      find.widgetWithText(TextFormField, const AppStrings('en').roleHint),
      'Custom Mobile Role',
    );

    completer.complete(
      const ApplicationDraft(
        companyName: 'PT Should Not Overwrite',
        roleTitle: 'Fetched Role Should Not Overwrite',
        location: 'Bandung',
        jobType: JobType.internship,
      ),
    );
    await tester.pumpAndSettle();

    // User-typed Role & initial Company stay intact; missing Location is filled.
    expect(find.text('PT Awal'), findsOneWidget);
    expect(find.text('Custom Mobile Role'), findsOneWidget);
    expect(find.text('Fetched Role Should Not Overwrite'), findsNothing);
    expect(find.text('Bandung'), findsOneWidget);
    expect(
      find.text(const AppStrings('en').prefilledFromShareNote),
      findsOneWidget,
    );
  });

  testWidgets('returns to caller app on Back and Cancel when opened via share',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    var returnedCount = 0;

    await tester.pumpWidget(
      RepositoryProvider.value(
        value: db,
        child: BlocProvider(
          create: (_) => ApplicationsBloc(db),
          child: AppLocaleScope(
            strings: const AppStrings('id'),
            child: MaterialApp(
              theme: AppTheme.light(AppColorPalette.indigo),
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ApplicationFormPage(
                            initialDraft: const ApplicationDraft(
                              sourcePlatform: 'LinkedIn',
                            ),
                            returnToCallerOnCancel: true,
                            onReturnToCaller: () => returnedCount++,
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Share Form'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Share Form'));
    await tester.pumpAndSettle();

    expect(find.byType(ApplicationFormPage), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(find.byType(ApplicationFormPage), findsNothing);
    expect(returnedCount, 1);

    // Also verify Cancel button triggers return-to-caller
    await tester.tap(find.text('Open Share Form'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(const AppStrings('id').cancel));
    await tester.pumpAndSettle();

    expect(find.byType(ApplicationFormPage), findsNothing);
    expect(returnedCount, 2);
  });

  testWidgets('shows Retry button when URL enrichment returns null and fills on retry',
      (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final fetcher = _SequenceMetadataFetcher([
      null,
      const ApplicationDraft(
        companyName: 'eBricks Inc',
        roleTitle: 'Flutter Developer',
        location: 'Lembang',
      ),
    ]);

    await tester.pumpWidget(
      _wrapForm(
        db: db,
        draft: const ApplicationDraft(
          vacancyUrl: 'https://www.linkedin.com/jobs/view/4439180226/',
          sourcePlatform: 'LinkedIn',
        ),
        fetcher: fetcher,
        languageCode: 'id',
      ),
    );
    await tester.pumpAndSettle();

    expect(fetcher.calls, 1);
    expect(
      find.text(const AppStrings('id').fetchJobDetailsIncomplete),
      findsOneWidget,
    );
    expect(
      find.text(const AppStrings('id').retryFetchJobDetails),
      findsOneWidget,
    );

    await tester.tap(find.text(const AppStrings('id').retryFetchJobDetails));
    await tester.pumpAndSettle();

    expect(fetcher.calls, 2);
    expect(find.text('eBricks Inc'), findsOneWidget);
    expect(find.text('Flutter Developer'), findsOneWidget);
    expect(find.text('Lembang'), findsOneWidget);
    expect(
      find.text(const AppStrings('id').prefilledFromShareNote),
      findsOneWidget,
    );
  });
}
