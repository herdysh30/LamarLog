import 'package:flutter_test/flutter_test.dart';
import 'package:lamarlog/core/enums/application_enums.dart';
import 'package:lamarlog/core/utils/shared_job_parser.dart';

void main() {
  group('SharedJobParser', () {
    test('parses LinkedIn share text with company and URL', () {
      const shared =
          'Check out this job at PT GoTo Gojek Tokopedia Tbk: https://www.linkedin.com/jobs/view/3901234567/';
      final draft = SharedJobParser.parse(text: shared);

      expect(draft.companyName, 'PT GoTo Gojek Tokopedia Tbk');
      expect(draft.sourcePlatform, 'LinkedIn');
      expect(
        draft.vacancyUrl,
        'https://www.linkedin.com/jobs/view/3901234567/',
      );
      expect(draft.needsUrlEnrichment, isTrue); // roleTitle is still missing
    });

    test('parses LinkedIn og:title hiring pattern with role, company, location',
        () {
      final draft = SharedJobParser.parse(
        subject: 'Acme Tech hiring Senior Flutter Developer in Jakarta Selatan | LinkedIn',
        text: 'https://www.linkedin.com/jobs/view/99887766/',
      );

      expect(draft.companyName, 'Acme Tech');
      expect(draft.roleTitle, 'Senior Flutter Developer');
      expect(draft.location, 'Jakarta Selatan');
      expect(draft.sourcePlatform, 'LinkedIn');
      expect(draft.needsUrlEnrichment, isFalse);
    });

    test('parses Glints share URL slug and Indonesian internship keywords', () {
      final draft = SharedJobParser.parse(
        subject: 'Mobile Developer Intern di PT Karya Anak Bangsa - Glints',
        text:
            'Lowongan Magang Remote di Jakarta. Gaji Rp 4.5 jt /bulan.\nhttps://glints.com/id/opportunities/jobs/mobile-developer-intern/abc-123',
      );

      expect(draft.roleTitle, 'Mobile Developer Intern');
      expect(draft.companyName, 'PT Karya Anak Bangsa');
      expect(draft.sourcePlatform, 'Glints');
      expect(draft.jobType, JobType.internship);
      expect(draft.workplaceType, WorkplaceType.remote);
      expect(draft.expectedSalary, 4500000);
      expect(draft.currency, 'IDR');
      expect(draft.salaryPeriod, SalaryPeriod.monthly);
      expect(draft.location, 'Jakarta');
    });

    test('derives role title from Glints URL slug when only URL is shared', () {
      final draft = SharedJobParser.parse(
        text:
            'https://glints.com/id/opportunities/jobs/flutter-engineer-123456',
      );

      expect(draft.sourcePlatform, 'Glints');
      expect(draft.roleTitle, 'Flutter Engineer');
      expect(draft.needsUrlEnrichment, isTrue);
    });

    test('parses JobStreet share format with salary and contract', () {
      final draft = SharedJobParser.parse(
        text:
            'Check out this job on JobStreet: Backend Engineer (Contract) - PT Nusantara Cloud | JobStreet\n'
            'Hybrid • Bandung • Rp 15.000.000\n'
            'https://id.jobstreet.com/job/77123456',
      );

      expect(draft.roleTitle, 'Backend Engineer (Contract)');
      expect(draft.companyName, 'PT Nusantara Cloud');
      expect(draft.sourcePlatform, 'JobStreet');
      expect(draft.jobType, JobType.contract);
      expect(draft.workplaceType, WorkplaceType.hybrid);
      expect(draft.location, 'Bandung');
      expect(draft.expectedSalary, 15000000);
    });

    test('parses Kalibrr & Dealls share links and USD yearly salary', () {
      final kalibrr = SharedJobParser.parse(
        subject: 'Product Designer at FinTech Labs | Kalibrr',
        text: 'Full-time Onsite USD 48,000/yr https://www.kalibrr.com/c/fintech/jobs/1234',
      );
      expect(kalibrr.roleTitle, 'Product Designer');
      expect(kalibrr.companyName, 'FinTech Labs');
      expect(kalibrr.sourcePlatform, 'Kalibrr');
      expect(kalibrr.jobType, JobType.fullTime);
      expect(kalibrr.workplaceType, WorkplaceType.onsite);
      expect(kalibrr.currency, 'USD');
      expect(kalibrr.expectedSalary, 48000);
      expect(kalibrr.salaryPeriod, SalaryPeriod.yearly);

      final dealls = SharedJobParser.parse(
        text: 'UI/UX Freelance di Studio Kreatif\nKontak: hr@studiokreatif.id\nhttps://dealls.com/loker/ui-ux-1',
      );
      expect(dealls.sourcePlatform, 'Dealls');
      expect(dealls.jobType, JobType.freelance);
      expect(dealls.recruiterContact, 'hr@studiokreatif.id');
    });

    test('returns empty draft on blank input', () {
      final draft = SharedJobParser.parse(text: '   ', subject: '');
      expect(draft.hasAnyData, isFalse);
      expect(draft.needsUrlEnrichment, isFalse);
    });

    test('parses real JobStreet WA share with subject and "from" separator', () {
      final draft = SharedJobParser.parse(
        subject: 'I found this job for you on Jobstreet',
        text:
            'Check out this job on Jobstreet: IT Web Developer from PT Arthagraha General Insurance - https://id.jobstreet.com/job/96057307?tracking=SHR-AND-SharedJob-asia-4',
      );

      expect(draft.roleTitle, 'IT Web Developer');
      expect(draft.companyName, 'PT Arthagraha General Insurance');
      expect(draft.sourcePlatform, 'JobStreet');
      expect(
        draft.vacancyUrl,
        'https://id.jobstreet.com/job/96057307?tracking=SHR-AND-SharedJob-asia-4',
      );
    });

    test('never turns LinkedIn /jobs/view/<id>/ into roleTitle "View"', () {
      final draft = SharedJobParser.parse(
        text: 'https://www.linkedin.com/jobs/view/4439180226/',
      );

      expect(draft.sourcePlatform, 'LinkedIn');
      expect(draft.roleTitle, isNull);
      expect(draft.companyName, isNull);
      expect(draft.needsUrlEnrichment, isTrue);
    });

    test('parses real Glints WA share text with company and role', () {
      const glintsText = '''[Info Loker Menarik]
PT Prima Vista Solusi sedang membuka lowongan Android Developer!
Daftar dan chat langsung dengan HRD di aplikasi Glints biar #CepatDapatKerja

https://glints.com/id/opportunities/jobs/android-developer/d38621c0-13fb-4856-b6c4-15c97922c034/share/dddfa897-38a1-4b54-a59c-7f30e5b2c0e0''';

      final draft = SharedJobParser.parse(text: glintsText);
      expect(draft.companyName, 'PT Prima Vista Solusi');
      expect(draft.roleTitle, 'Android Developer');
      expect(draft.sourcePlatform, 'Glints');
    });

    test('parses LinkedIn Jobs subject/title with Company - Jakarta Raya, Indonesia',
        () {
      final atFormat = SharedJobParser.parse(
        text:
            'Check out this job at Ruang Partners - Jakarta Raya, Indonesia | LinkedIn Jobs: https://www.linkedin.com/jobs/view/4439180226/',
        subject: 'Mobile Engineer di Ruang Partners - Jakarta Raya, Indonesia | LinkedIn Jobs',
      );
      expect(atFormat.roleTitle, 'Mobile Engineer');
      expect(atFormat.companyName, 'Ruang Partners');
      expect(atFormat.location, 'Jakarta Raya, Indonesia');
      expect(atFormat.sourcePlatform, 'LinkedIn');

      final dashFormat = SharedJobParser.parse(
        subject:
            'Mobile Engineer - Ruang Partners - Jakarta Raya, Indonesia | LinkedIn Jobs',
        text: 'https://www.linkedin.com/jobs/view/4439180226/',
      );
      expect(dashFormat.roleTitle, 'Mobile Engineer');
      expect(dashFormat.companyName, 'Ruang Partners');
      expect(dashFormat.location, 'Jakarta Raya, Indonesia');
      expect(dashFormat.sourcePlatform, 'LinkedIn');
    });

    test('never assigns platform name LinkedIn as location or company', () {
      final draft = SharedJobParser.parse(
        subject: 'Android Developer | LinkedIn',
        text: 'Check out this job on LinkedIn: https://www.linkedin.com/jobs/view/4439180226/',
      );
      expect(draft.sourcePlatform, 'LinkedIn');
      expect(draft.location, isNull);
      expect(draft.companyName, isNull);
    });

    test('splits Grab - Area DKI Jakarta and Indonesian hiring phrases cleanly',
        () {
      final hiringId = SharedJobParser.parse(
        subject:
            'Grab sedang merekrut Android Developer di Area DKI Jakarta | LinkedIn',
        text: 'https://www.linkedin.com/jobs/view/4439180226/',
      );
      expect(hiringId.companyName, 'Grab');
      expect(hiringId.roleTitle, 'Android Developer');
      expect(hiringId.location, 'Area DKI Jakarta');
      expect(hiringId.sourcePlatform, 'LinkedIn');

      final dashArea = SharedJobParser.parse(
        subject: 'Android Developer di Grab - Area DKI Jakarta | LinkedIn',
        text: 'https://www.linkedin.com/jobs/view/4439180226/',
      );
      expect(dashArea.companyName, 'Grab');
      expect(dashArea.roleTitle, 'Android Developer');
      expect(dashArea.location, 'Area DKI Jakarta');
    });

    test('splits Company - Sub-city/District like eBricks Inc - Lembang cleanly',
        () {
      final lembang = SharedJobParser.parse(
        subject: 'Flutter Developer di eBricks Inc - Lembang | LinkedIn',
        text: 'https://www.linkedin.com/jobs/view/4439180226/',
      );
      expect(lembang.roleTitle, 'Flutter Developer');
      expect(lembang.companyName, 'eBricks Inc');
      expect(lembang.location, 'Lembang');
      expect(lembang.sourcePlatform, 'LinkedIn');

      final nonLocSuffix = SharedJobParser.parse(
        subject: 'Designer at Studio X - Contract | Glints',
        text: 'https://glints.com/id/opportunities/jobs/designer/123',
      );
      expect(nonLocSuffix.companyName, isNot('Studio X'));
      expect(nonLocSuffix.location, isNot('Contract'));
    });

    test('canonicalizes Glints /share/<id> URLs and detects English cities', () {
      final glints = SharedJobParser.parse(
        text:
            'https://glints.com/id/opportunities/jobs/android-developer/d38621c0-13fb-4856-b6c4-15c97922c034/share/dddfa897-38a1-4b54-a59c-7f30e5b2c0e0',
      );
      expect(
        glints.vacancyUrl,
        'https://glints.com/id/opportunities/jobs/android-developer/d38621c0-13fb-4856-b6c4-15c97922c034',
      );

      final jobstreetEn = SharedJobParser.parse(
        text:
            'Check out this job on Jobstreet: Data Analyst from PT Mega Corp (South Jakarta, Jakarta) - https://id.jobstreet.com/job/12345',
      );
      expect(jobstreetEn.location, 'South Jakarta');
    });
  });
}
