import 'package:chantipoint/src/admin/admin_models.dart';
import 'package:chantipoint/src/attendance/attendance_models.dart';
import 'package:flutter_test/flutter_test.dart';

AdminSession row(
  String start,
  String? end, {
  String? state,
  String review = 'normal',
}) => AdminSession(
  employeeId: 'employee',
  monitoringStatus: 'not_applicable',
  session: WorkSession(
    id: 'session',
    locationContext: 'factory',
    lifecycleStatus: state ?? (end == null ? 'active' : 'closed_manual'),
    startedAt: DateTime.parse(start),
    endedAt: end == null ? null : DateTime.parse(end),
    reviewStatus: review,
  ),
);

void main() {
  test('Montréal month boundaries include DST changes, independent of host timezone', () {
    final march = AdminMonth(2026, 3), november = AdminMonth(2026, 11);
    expect(march.fromUtc, DateTime.utc(2026, 3, 1, 5));
    expect(march.untilUtc, DateTime.utc(2026, 4, 1, 4));
    expect(march.untilUtc.difference(march.fromUtc).inHours, 743);
    expect(november.fromUtc, DateTime.utc(2026, 11, 1, 4));
    expect(november.untilUtc, DateTime.utc(2026, 12, 1, 5));
    expect(november.untilUtc.difference(november.fromUtc).inHours, 721);
  });
  test('cross-month session is split exactly, not attributed wholly to start month', () {
    final session = row('2026-11-01T03:30:00Z', '2026-11-01T04:30:00Z');
    expect(
      AdminMonth(2026, 10).contribution(session.session),
      const Duration(minutes: 30),
    );
    expect(
      AdminMonth(2026, 11).contribution(session.session),
      const Duration(minutes: 30),
    );
  });
  test('overnight work and repeated DST clock hour use UTC elapsed time', () {
    final totals = AttendanceTotals.calculate(AdminMonth(2026, 11), [
      row('2026-11-01T05:30:00Z', '2026-11-01T06:30:00Z'),
      row('2026-11-10T04:00:00Z', '2026-11-10T12:00:00Z'),
    ]);
    expect(totals.duration, const Duration(hours: 9));
    expect(totals.completed, 2);
  });
  test('open, voided and review-needed records are counted separately', () {
    final totals = AttendanceTotals.calculate(AdminMonth(2026, 11), [
      row('2026-10-10T12:00:00Z', null, review: 'anomaly_open'),
      row('2026-11-10T12:00:00Z', '2026-11-10T20:00:00Z', state: 'voided'),
      row(
        '2026-11-11T12:00:00Z',
        '2026-11-11T20:00:00Z',
        review: 'correction_pending',
      ),
    ]);
    expect(totals.completed, 1);
    expect(totals.incomplete, 1);
    expect(totals.voided, 1);
    expect(totals.needingReview, 2);
    expect(totals.duration, const Duration(hours: 8));
  });
  test('half-open month excludes end-at-start and start-at-end sessions', () {
    final m = AdminMonth(2026, 11);
    final total = AttendanceTotals.calculate(m, [
      row('2026-11-01T03:00:00Z', '2026-11-01T04:00:00Z'),
      row('2026-12-01T05:00:00Z', '2026-12-01T06:00:00Z'),
    ]);
    expect(total.completed, 0);
    expect(total.duration, Duration.zero);
  });
  test('exact microseconds survive summation for forthcoming export', () {
    final totals = AttendanceTotals.calculate(AdminMonth(2026, 11), [
      row('2026-11-10T12:00:00Z', '2026-11-10T12:00:30.000001Z'),
      row('2026-11-11T12:00:00Z', '2026-11-11T12:00:30.000001Z'),
    ]);
    expect(totals.duration.inMicroseconds, 60000002);
    expect(attendanceDuration(totals.duration), '0 h 01');
  });
  test('year rollover and leap February are calendar-based', () {
    expect(AdminMonth(2026, 12).untilUtc, DateTime.utc(2027, 1, 1, 5));
    final leap = AdminMonth(2028, 2);
    expect(leap.untilUtc.difference(leap.fromUtc), const Duration(days: 29));
  });
}
