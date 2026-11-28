import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:chantipoint/src/admin/admin_excel.dart';
import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

const alice = AdminEmployee(
  id: 'alice',
  name: 'Alice Exemple',
  email: 'alice@example.test',
  status: 'active',
);
const bob = AdminEmployee(
  id: 'bob',
  name: 'Bob Exemple',
  email: 'bob@example.test',
  status: 'active',
);
AdminSession presence(
  String start,
  String? end, {
  String employee = 'alice',
  String? state,
  String review = 'normal',
  String note = '',
  String site = 'Chantier Exemple',
}) => AdminSession(
  employeeId: employee,
  monitoringStatus: 'not_applicable',
  session: WorkSession(
    id: 'fixture',
    locationContext: 'external_worksite',
    lifecycleStatus: state ?? (end == null ? 'active' : 'closed_manual'),
    startedAt: DateTime.parse(start),
    endedAt: end == null ? null : DateTime.parse(end),
    reviewStatus: review,
    employeeNote: note,
    siteDescription: site,
  ),
);
AdminSnapshot snapshot(
  List<AdminSession> rows, {
  List<AdminEmployee> employees = const [alice],
}) => AdminSnapshot(
  companyName: 'Entreprise Exemple',
  employees: employees,
  sessions: rows,
);
Excel decode(AdminWorkbook report) => Excel.decodeBytes(report.bytes);
CellValue? value(Sheet sheet, int row, int column) =>
    sheet.rows[row][column]?.value;
int count(Sheet sheet, int row, int column) =>
    (value(sheet, row, column) as IntCellValue).value;

Archive archive(AdminWorkbook report) => ZipDecoder().decodeBytes(report.bytes);
XmlDocument part(Archive zip, String name) =>
    XmlDocument.parse(utf8.decode(zip.findFile(name)!.content as List<int>));
double numericDuration(AdminWorkbook report, String cell) {
  final xml = part(archive(report), 'xl/worksheets/sheet2.xml');
  final element = xml
      .findAllElements('c')
      .singleWhere((c) => c.getAttribute('r') == cell);
  return double.parse(element.getElement('v')!.innerText);
}

void main() {
  final october = AdminMonth(2026, 10);
  test(
    'genuine two-sheet workbook matches 3 sessions, 23 minutes, 1 review',
    () {
      final report = createAdminWorkbook(
        snapshot([
          for (var day = 25; day <= 27; day++)
            presence(
              '2026-10-${day}T12:00:00Z',
              '2026-10-${day}T12:07:40Z',
              review: day == 25 ? 'anomaly_open' : 'normal',
            ),
        ]),
        october,
      );
      expect(report.bytes.take(2), [0x50, 0x4b]);
      expect(report.filename, 'ChantiPoint-presences-2026-10.xlsx');
      final book = decode(report);
      expect(book.tables.keys, ['Récapitulatif', 'Détail des présences']);
      final summary = book['Récapitulatif'],
          detail = book['Détail des présences'];
      expect(count(summary, 8, 1), 3);
      expect(count(summary, 8, 2), 23);
      expect(count(summary, 8, 4), 1);
      expect(value(detail, 7, 1), isA<DateTimeCellValue>());
      expect((value(detail, 7, 1) as DateTimeCellValue).hour, 8);
      expect(value(detail, 7, 2).toString(), 'UTC-04:00');
      expect(detail.maxRows, 10);
    },
  );
  test('employee filter affects both sheets and excludes other employees', () {
    final book = decode(
      createAdminWorkbook(
        snapshot(
          [
            presence('2026-10-25T12:00:00Z', '2026-10-25T13:00:00Z'),
            presence(
              '2026-10-25T12:00:00Z',
              '2026-10-25T14:00:00Z',
              employee: 'bob',
            ),
          ],
          employees: [alice, bob],
        ),
        october,
        employeeId: 'bob',
      ),
    );
    expect(count(book['Récapitulatif'], 8, 2), 120);
    expect(value(book['Détail des présences'], 7, 0).toString(), bob.name);
    expect(book['Détail des présences'].maxRows, 8);
    expect(
      () => createAdminWorkbook(snapshot([]), october, employeeId: 'missing'),
      throwsArgumentError,
    );
  });
  test(
    'empty month retains headers, zero totals and an empty-period message',
    () {
      final book = decode(
        createAdminWorkbook(
          snapshot([presence('2026-10-25T12:00:00Z', '2026-10-25T13:00:00Z')]),
          AdminMonth(2026, 11),
        ),
      );
      expect(count(book['Récapitulatif'], 8, 1), 0);
      expect(count(book['Récapitulatif'], 8, 2), 0);
      expect(
        value(book['Détail des présences'], 7, 0).toString(),
        'Aucune session pour cette période.',
      );
    },
  );
  test('cross-month and DST exports reuse elapsed-time monthly allocation', () {
    final crossing = snapshot([
      presence('2026-11-01T03:30:00Z', '2026-11-01T04:30:00Z'),
    ]);
    for (final month in [october, AdminMonth(2026, 11)]) {
      final book = decode(createAdminWorkbook(crossing, month));
      expect(count(book['Récapitulatif'], 8, 2), 30);
      expect(
        numericDuration(createAdminWorkbook(crossing, month), 'F8') * 1440,
        closeTo(30, 0.000001),
      );
    }
    final book = decode(
      createAdminWorkbook(
        snapshot([presence('2026-11-01T05:30:00Z', '2026-11-01T06:30:00Z')]),
        AdminMonth(2026, 11),
      ),
    );
    final detail = book['Détail des présences'];
    expect(count(book['Récapitulatif'], 8, 2), 60);
    expect((value(detail, 7, 1) as DateTimeCellValue).hour, 1);
    expect((value(detail, 7, 3) as DateTimeCellValue).hour, 1);
    expect(value(detail, 7, 2).toString(), 'UTC-04:00');
    expect(value(detail, 7, 4).toString(), 'UTC-05:00');
  });
  test(
    'incomplete and voided sessions are identified and excluded from duration',
    () {
      final book = decode(
        createAdminWorkbook(
          snapshot([
            presence('2026-10-25T12:00:00Z', null),
            presence(
              '2026-10-25T12:00:00Z',
              '2026-10-25T13:00:00Z',
              state: 'voided',
            ),
          ]),
          october,
        ),
      );
      final summary = book['Récapitulatif'];
      expect(count(summary, 8, 1), 0);
      expect(count(summary, 8, 2), 0);
      expect(count(summary, 8, 5), 1);
      expect(count(summary, 8, 6), 1);
      expect(value(book['Détail des présences'], 7, 3), isNull);
      expect(value(book['Détail des présences'], 7, 9).toString(), 'En cours');
      expect(value(book['Détail des présences'], 8, 9).toString(), 'Annulée');
    },
  );
  test('untrusted formula-like notes and names remain explicit text cells', () {
    for (final malicious in [
      '=1+1',
      '+SUM(A1:A2)',
      '-1+2',
      '@SUM(A1)',
      '\t=1+1',
      '\r=1+1',
      ' =HYPERLINK("https://example.test")',
    ]) {
      final employee = AdminEmployee(
        id: alice.id,
        name: malicious,
        email: alice.email,
        status: alice.status,
      );
      final book = decode(
        createAdminWorkbook(
          snapshot(
            [
              presence(
                '2026-10-25T12:00:00Z',
                '2026-10-25T13:00:00Z',
                note: malicious,
                site: malicious,
              ),
            ],
            employees: [employee],
          ),
          october,
        ),
      );
      expect(value(book['Détail des présences'], 7, 8), isA<TextCellValue>());
      expect(value(book['Détail des présences'], 7, 8).toString(), malicious);
      for (final sheet in book.tables.values) {
        for (final row in sheet.rows) {
          expect(row.every((cell) => cell?.value is! FormulaCellValue), isTrue);
        }
      }
    }
  });
  test('exports every supplied matching row beyond a single REST page', () {
    final book = decode(
      createAdminWorkbook(
        snapshot([
          for (var i = 0; i < 205; i++)
            presence('2026-10-25T12:00:00Z', '2026-10-25T12:01:00Z'),
        ]),
        october,
      ),
    );
    expect(count(book['Récapitulatif'], 8, 1), 205);
    expect(count(book['Récapitulatif'], 8, 2), 205);
    expect(book['Détail des présences'].maxRows, 212);
  });
  test(
    'OOXML style counts, references and plain readable headers are valid',
    () {
      final report = createAdminWorkbook(
        snapshot([presence('2026-10-25T12:00:00Z', '2026-10-25T12:07:12Z')]),
        october,
      );
      final zip = archive(report);
      final styles = part(zip, 'xl/styles.xml').rootElement;
      for (final name in [
        'numFmts',
        'fonts',
        'fills',
        'borders',
        'cellStyleXfs',
        'cellXfs',
        'cellStyles',
      ]) {
        final group = styles.getElement(name)!;
        expect(
          int.parse(group.getAttribute('count')!),
          group.childElements.length,
          reason: '$name count must describe actual children',
        );
      }
      final fonts = styles.getElement('fonts')!.childElements.toList();
      final fills = styles.getElement('fills')!.childElements.toList();
      final borders = styles.getElement('borders')!.childElements.toList();
      final xfs = styles.getElement('cellXfs')!.childElements.toList();
      final bases = styles.getElement('cellStyleXfs')!.childElements.toList();
      final formats = styles
          .getElement('numFmts')!
          .childElements
          .map((n) => int.parse(n.getAttribute('numFmtId')!))
          .toSet();
      for (final xf in [...xfs, ...bases]) {
        expect(
          int.parse(xf.getAttribute('fontId')!),
          inInclusiveRange(0, fonts.length - 1),
        );
        expect(
          int.parse(xf.getAttribute('fillId')!),
          inInclusiveRange(0, fills.length - 1),
        );
        expect(
          int.parse(xf.getAttribute('borderId')!),
          inInclusiveRange(0, borders.length - 1),
        );
        final format = int.parse(xf.getAttribute('numFmtId')!);
        expect(format < 164 || formats.contains(format), isTrue);
      }
      for (final file in zip.files.where(
        (f) => f.name.startsWith('xl/worksheets/') && f.name.endsWith('.xml'),
      )) {
        final xml = XmlDocument.parse(utf8.decode(file.content as List<int>));
        for (final cell in xml.findAllElements('c')) {
          final index = int.parse(cell.getAttribute('s') ?? '0');
          expect(index, inInclusiveRange(0, xfs.length - 1));
          if (RegExp(r'^[A-Z]+7$').hasMatch(cell.getAttribute('r')!)) {
            final font = fonts[int.parse(xfs[index].getAttribute('fontId')!)];
            expect(font.getElement('b'), isNotNull);
            expect(
              font.getElement('color'),
              isNull,
            ); // Default black, never white-on-no-fill.
            expect(xfs[index].getAttribute('fillId'), '0');
          }
        }
      }
      expect(numericDuration(report, 'F8') * 86400, closeTo(432, 0.000001));
      expect(decode(report)['Détail des présences'].maxColumns, 11);
    },
  );
  test(
    'h:mm:ss values retain sub-second precision and durations over 24 hours',
    () {
      final report = createAdminWorkbook(
        snapshot([
          presence('2026-10-25T12:00:00Z', '2026-10-26T14:00:00.123456Z'),
        ]),
        october,
      );
      expect(
        numericDuration(report, 'F8') * Duration.microsecondsPerDay,
        closeTo(const Duration(hours: 26).inMicroseconds + 123456, 1),
      );
      final styles = part(archive(report), 'xl/styles.xml');
      expect(
        styles
            .findAllElements('numFmt')
            .any((e) => e.getAttribute('formatCode') == '[h]:mm:ss'),
        isTrue,
      );
    },
  );
}
