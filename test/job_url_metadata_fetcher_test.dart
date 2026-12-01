import 'package:flutter_test/flutter_test.dart';
import 'package:lamarlog/core/enums/application_enums.dart';
import 'package:lamarlog/core/services/job_url_metadata_fetcher.dart';

void main() {
  group('JobUrlMetadataFetcher.parseHtml', () {
    test('extracts Schema.org JobPosting JSON-LD fields accurately', () {
      const html = '''
        <!doctype html>
        <html>
          <head>
            <title>Ignored Title</title>
            <script type="application/ld+json">
              {
                "@context": "https://schema.org/",
                "@type": "JobPosting",
                "title": "Software Engineer Intern &amp; Mobile",
                "hiringOrganization": {
                  "@type": "Organization",
                  "name": "PT Teknologi Maju"
                },
                "jobLocationType": "TELECOMMUTE",
                "employmentType": "INTERN",
                "jobLocation": {
                  "@type": "Place",
                  "address": {
                    "@type": "PostalAddress",
                    "addressLocality": "Jakarta Selatan",
                    "addressRegion": "DKI Jakarta"
                  }
                },
                "baseSalary": {
                  "@type": "MonetaryAmount",
                  "currency": "IDR",
                  "value": {
                    "@type": "QuantitativeValue",
                    "minValue": 5000000,
                    "unitText": "MONTH"
                  }
                }
              }
            </script>
          </head>
          <body></body>
        </html>
      ''';

      final draft = JobUrlMetadataFetcher.parseHtml(
        html,
        url: 'https://www.linkedin.com/jobs/view/12345',
      );

      expect(draft.roleTitle, 'Software Engineer Intern & Mobile');
      expect(draft.companyName, 'PT Teknologi Maju');
      expect(draft.location, 'Jakarta Selatan, DKI Jakarta');
      expect(draft.workplaceType, WorkplaceType.remote);
      expect(draft.jobType, JobType.internship);
      expect(draft.expectedSalary, 5000000);
      expect(draft.currency, 'IDR');
      expect(draft.salaryPeriod, SalaryPeriod.monthly);
      expect(draft.sourcePlatform, 'LinkedIn');
      expect(draft.vacancyUrl, 'https://www.linkedin.com/jobs/view/12345');
    });

    test('falls back to OpenGraph meta tags when JSON-LD is absent', () {
      const html = '''
        <!doctype html>
        <html>
          <head>
            <meta property="og:title" content="QA Engineer at PT Cipta Karya | Glints" />
            <meta property="og:description" content="Hybrid position in Surabaya. Contract 12 months." />
          </head>
        </html>
      ''';

      final draft = JobUrlMetadataFetcher.parseHtml(
        html,
        url: 'https://glints.com/id/opportunities/jobs/qa-engineer/999',
      );

      expect(draft.roleTitle, 'QA Engineer');
      expect(draft.companyName, 'PT Cipta Karya');
      expect(draft.sourcePlatform, 'Glints');
      expect(draft.workplaceType, WorkplaceType.hybrid);
      expect(draft.jobType, JobType.contract);
      expect(draft.location, 'Surabaya');
    });

    test('ignores Cloudflare Just a moment challenge pages', () {
      const html = '''
        <!DOCTYPE html><html lang="en-US"><head><title>Just a moment...</title></head><body></body></html>
      ''';

      final draft = JobUrlMetadataFetcher.parseHtml(
        html,
        url: 'https://id.jobstreet.com/job/96057307',
      );

      expect(draft.roleTitle, isNull);
      expect(draft.companyName, isNull);
      expect(draft.hasAnyData, isFalse);
    });

    test('parses Indonesian LinkedIn meta tags without letting og:description leak "LinkedIn." into location',
        () {
      const html = '''
        <!doctype html>
        <html>
          <head>
            <meta property="og:title" content="Android Developer di Grab - Area DKI Jakarta | LinkedIn" />
            <meta property="og:description" content="Diposting 12:00. Lihat lowongan ini dan lowongan serupa di LinkedIn." />
          </head>
        </html>
      ''';

      final draft = JobUrlMetadataFetcher.parseHtml(
        html,
        url: 'https://www.linkedin.com/jobs/view/4439180226/',
      );

      expect(draft.roleTitle, 'Android Developer');
      expect(draft.companyName, 'Grab');
      expect(draft.location, 'Area DKI Jakarta');
      expect(draft.sourcePlatform, 'LinkedIn');
    });
  });
}
