import 'dart:typed_data';

import 'package:excel/excel.dart';

import '../time/business_time.dart';
import 'admin_models.dart';

final class AdminWorkbook {
  const AdminWorkbook(this.bytes, this.filename);
  final Uint8List bytes;
  final String filename;
}

/// Serializes the existing reporting model; all calculations stay in M3.1.
AdminWorkbook createAdminWorkbook(
  AdminSnapshot snapshot,
  AdminMonth month, {
  String? employeeId,
}) {
  final employees = snapshot.employees
      .where((e) => employeeId == null || e.id == employeeId)
      .toList();
  if (employeeId != null && employees.length != 1) {
    throw ArgumentError('Employee filter unavailable');
  }
  final ids = employees.map((e) => e.id).toSet();
  final sessions = snapshot.sessions
      .where((s) => ids.contains(s.employeeId) && month.overlaps(s.session))
      .toList();
  final names = {for (final e in employees) e.id: e.name};
  final period = '${month.year}-${month.month.toString().padLeft(2, '0')}';
  final excel = Excel.createExcel();
  final defaultSheet = excel.getDefaultSheet()!;
  excel.rename(defaultSheet, 'Récapitulatif');
  final summary = excel['Récapitulatif'];
  final detail = excel['Détail des présences'];
  excel.setDefaultSheet('Récapitulatif');
  final headerStyle = CellStyle(
    bold: true,
    // Plain black-on-white avoids excel 4.0.6's missing-fill and colored-font
    // serialization defects; headings stay readable in Excel 2016.
    textWrapping: TextWrapping.WrapText,
  );
  final durationStyle = CellStyle(
    numberFormat: const CustomNumericNumFormat(formatCode: '[h]:mm:ss'),
  );
  final dateStyle = CellStyle(
    numberFormat: const CustomDateTimeNumFormat(
      formatCode: 'dd/mm/yyyy hh:mm:ss',
    ),
  );
  // Explicit shared-string cells never promote user text to formulas, even
  // when it starts with '=', '+', '-', '@', whitespace or control characters.
  TextCellValue text(String value) => TextCellValue(
    value.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), ''),
  );
  void row(Sheet sheet, List<CellValue?> cells) => sheet.appendRow(cells);
  void metadata(Sheet sheet, String title) {
    row(sheet, [text(title)]);
    row(sheet, [text('Entreprise'), text(snapshot.companyName)]);
    row(sheet, [text('Période'), text(period)]);
    row(sheet, [
      text('Filtre employé'),
      text(employeeId == null ? 'Tous les employés' : employees.single.name),
    ]);
    row(sheet, [
      text(
        'Heure de Montréal · America/Montreal. Durées calculées en UTC; affichage h:mm:ss arrondi à la seconde, précision numérique conservée.',
      ),
    ]);
    row(sheet, [
      text(
        'Sessions incomplètes et annulées exclues des durées. Présence, sans validation de paie.',
      ),
    ]);
  }

  void headers(Sheet sheet, List<String> labels) {
    row(sheet, labels.map(text).toList());
    for (var column = 0; column < labels.length; column++) {
      sheet
              .cell(
                CellIndex.indexByColumnRow(columnIndex: column, rowIndex: 6),
              )
              .cellStyle =
          headerStyle;
      sheet.setColumnWidth(column, column == 0 ? 30 : 24);
    }
    sheet.setRowHeight(6, 42);
  }

  void style(Sheet sheet, int column, int rowIndex, CellStyle value) {
    sheet
            .cell(
              CellIndex.indexByColumnRow(
                columnIndex: column,
                rowIndex: rowIndex,
              ),
            )
            .cellStyle =
        value;
  }

  DoubleCellValue duration(Duration value) =>
      DoubleCellValue(value.inMicroseconds / Duration.microsecondsPerDay);
  void totalsRow(String name, AttendanceTotals total, {bool overall = false}) {
    final index = summary.maxRows;
    row(summary, [
      text(name),
      IntCellValue(total.completed),
      IntCellValue(total.duration.inMinutes),
      duration(total.duration),
      IntCellValue(total.needingReview),
      IntCellValue(total.incomplete),
      IntCellValue(total.voided),
    ]);
    style(summary, 3, index, durationStyle);
    if (overall) {
      for (var c = 0; c < 7; c++) {
        final cell = summary.cell(
          CellIndex.indexByColumnRow(columnIndex: c, rowIndex: index),
        );
        cell.cellStyle = (cell.cellStyle ?? CellStyle()).copyWith(
          boldVal: true,
        );
      }
    }
  }

  metadata(summary, 'ChantiPoint — Récapitulatif des présences');
  headers(summary, [
    'Employé',
    'Sessions terminées',
    'Présence (minutes affichées)',
    'Présence (h:mm:ss)',
    'À examiner',
    'Incomplètes',
    'Annulées',
  ]);
  for (final employee in employees) {
    totalsRow(
      employee.name,
      AttendanceTotals.calculate(
        month,
        sessions.where((s) => s.employeeId == employee.id),
      ),
    );
  }
  totalsRow(
    'TOTAL',
    AttendanceTotals.calculate(month, sessions),
    overall: true,
  );
  metadata(detail, 'ChantiPoint — Détail des présences');
  headers(detail, [
    'Employé',
    'Entrée · Montréal',
    'Décalage UTC entrée',
    'Sortie · Montréal',
    'Décalage UTC sortie',
    'Présence ce mois (h:mm:ss)',
    'Classification',
    'Description du chantier',
    'Note de l’employé',
    'État de session',
    'Examen',
  ]);
  detail.setColumnWidth(7, 45);
  detail.setColumnWidth(8, 60);
  String offset(DateTime instant) {
    final value = toBusinessTime(instant).timeZoneOffset;
    return 'UTC${value.isNegative ? '-' : '+'}'
        '${value.inHours.abs().toString().padLeft(2, '0')}:'
        '${(value.inMinutes.abs() % 60).toString().padLeft(2, '0')}';
  }

  for (final s in sessions) {
    final index = detail.maxRows, session = s.session;
    final start = toBusinessTime(session.startedAt);
    final end = session.endedAt == null
        ? null
        : toBusinessTime(session.endedAt!);
    final allocated = month.contribution(session);
    row(detail, [
      text(names[s.employeeId]!),
      DateTimeCellValue.fromDateTime(start),
      text(offset(session.startedAt)),
      end == null ? null : DateTimeCellValue.fromDateTime(end),
      end == null ? null : text(offset(session.endedAt!)),
      duration(allocated),
      text(adminLabel(session.locationContext)),
      text(session.siteDescription ?? ''),
      text(session.employeeNote ?? ''),
      text(adminLabel(session.lifecycleStatus)),
      text(adminLabel(session.reviewStatus ?? '')),
    ]);
    style(detail, 1, index, dateStyle);
    if (end != null) style(detail, 3, index, dateStyle);
    style(detail, 5, index, durationStyle);
    for (final column in [7, 8]) {
      style(
        detail,
        column,
        index,
        CellStyle(textWrapping: TextWrapping.WrapText),
      );
    }
    detail.setRowHeight(index, 45);
  }
  if (sessions.isEmpty) {
    row(detail, [text('Aucune session pour cette période.')]);
  }
  return AdminWorkbook(
    Uint8List.fromList(excel.encode()!),
    'ChantiPoint-presences-$period.xlsx',
  );
}
