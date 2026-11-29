import 'package:flutter/material.dart';

import '../auth/authorized_user.dart';
import '../time/business_time.dart';
import 'admin_browser.dart' as browser;
import 'admin_excel.dart';
import 'admin_models.dart';
import 'admin_preferences.dart';
import 'admin_repository.dart';
import 'admin_session_details.dart';
import '../employees/employee_management_panel.dart';
import '../employees/employee_management_repository.dart';

const adminMonths = [
  'Janvier',
  'Février',
  'Mars',
  'Avril',
  'Mai',
  'Juin',
  'Juillet',
  'Août',
  'Septembre',
  'Octobre',
  'Novembre',
  'Décembre',
];

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({
    super.key,
    required this.user,
    required this.repository,
    required this.onSignOut,
    this.initialMonth,
    this.preferences,
    this.onDownload,
    this.employeeRepository,
  });
  final AuthorizedUser user;
  final AdminRepository repository;
  final Future<void> Function() onSignOut;
  final AdminMonth? initialMonth;
  final AdminPreferences? preferences;
  final void Function(AdminWorkbook)? onDownload;
  final EmployeeManagementRepository? employeeRepository;
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late AdminMonth _month;
  AdminSnapshot? _snapshot;
  String? _error, _employee;
  bool _loading = true;
  bool _exporting = false;
  late final AdminPreferences _preferences;
  int _page = 0, _request = 0;
  AdminSession? _selected;
  @override
  void initState() {
    super.initState();
    _preferences = widget.preferences ?? AdminPreferences();
    final saved = _preferences.restore(widget.user);
    _month = widget.initialMonth ?? saved?.month ?? AdminMonth.now();
    _employee = saved?.employeeId;
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository)) {
      ++_request; // Old authorization may never publish a pending result.
      if (_snapshot == null) _load();
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    final repository = widget.repository;
    setState(() {
      _loading = true;
      _snapshot = null;
      _error = null;
      _selected = null;
    });
    try {
      final data = await repository.loadMonth(_month);
      if (!mounted || request != _request) return;
      if (!repository.isCurrent) throw const AdminFailure();
      setState(() {
        _snapshot = data;
        if (!data.employees.any((e) => e.id == _employee)) _employee = null;
        _loading = false;
      });
      _remember();
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _loading = false;
        _error = const AdminFailure().message;
      });
    }
  }

  void _remember() => _preferences.save(widget.user, _month, _employee);

  Future<void> _signOut() async {
    _preferences.clear();
    await widget.onSignOut();
  }

  Future<void> _export() async {
    if (_loading || _exporting || _snapshot == null) return;
    final request = _request, month = _month, employee = _employee;
    final repository = widget.repository;
    setState(() => _exporting = true);
    try {
      // Revalidate rights and fetch every matching page at export time.
      final data = await repository.loadMonth(month);
      if (!mounted ||
          request != _request ||
          !identical(repository, widget.repository) ||
          !repository.isCurrent) {
        return;
      }
      final report = createAdminWorkbook(data, month, employeeId: employee);
      if (!repository.isCurrent) return;
      final download = widget.onDownload;
      if (download != null) {
        download(report);
      } else {
        browser.downloadAdminWorkbook(report.bytes, report.filename);
      }
    } catch (_) {
      if (mounted && request == _request) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'L’export n’a pas pu être créé. Vérifiez votre accès et réessayez.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 960;
    final body = SelectionArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(wide ? 32 : 16),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: _selected != null && _snapshot != null
                ? AdminSessionDetails(
                    key: ValueKey(_selected!.session.id),
                    employee: _snapshot!.employees.firstWhere(
                      (e) => e.id == _selected!.employeeId,
                    ),
                    session: _selected!,
                    month: _month,
                    repository: widget.repository,
                    onBack: () => setState(() => _selected = null),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _page == 0 ? 'Présences' : 'Employés',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _snapshot?.companyName ??
                            'Administration de votre entreprise',
                      ),
                      const SizedBox(height: 24),
                      if (_page == 0) _filters(),
                      if (_loading)
                        const Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_error != null)
                        AdminMessage(message: _error!, onRetry: _load)
                      else if (_snapshot != null) ...[
                        if (_page == 0) ..._attendance() else ..._employees(),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('ChantiPoint · Administration'),
        actions: [
          if (wide)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: Text(widget.user.displayName)),
            ),
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _loading || _exporting ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Se déconnecter',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                NavigationRail(
                  extended: true,
                  selectedIndex: _page,
                  onDestinationSelected: _navigate,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.calendar_month_outlined),
                      label: Text('Présences'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.people_outline),
                      label: Text('Employés'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _page,
              onDestinationSelected: _navigate,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.calendar_month_outlined),
                  label: 'Présences',
                ),
                NavigationDestination(
                  icon: Icon(Icons.people_outline),
                  label: 'Employés',
                ),
              ],
            ),
    );
  }

  void _navigate(int value) => setState(() {
    _page = value;
    _selected = null;
  });

  Widget _filters() => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        SizedBox(
          width: 210,
          child: DropdownButtonFormField<int>(
            key: ValueKey('month-${_month.month}'),
            initialValue: _month.month,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Mois'),
            items: List.generate(
              12,
              (i) =>
                  DropdownMenuItem(value: i + 1, child: Text(adminMonths[i])),
            ),
            onChanged: _exporting
                ? null
                : (m) {
                    if (m != null) {
                      _month = AdminMonth(_month.year, m);
                      _remember();
                      _load();
                    }
                  },
          ),
        ),
        SizedBox(
          width: 140,
          child: DropdownButtonFormField<int>(
            key: ValueKey('year-${_month.year}'),
            initialValue: _month.year,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Année'),
            items: List.generate(
              101,
              (i) =>
                  DropdownMenuItem(value: 2000 + i, child: Text('${2000 + i}')),
            ),
            onChanged: _exporting
                ? null
                : (y) {
                    if (y != null) {
                      _month = AdminMonth(y, _month.month);
                      _remember();
                      _load();
                    }
                  },
          ),
        ),
        SizedBox(
          width: 285,
          child: DropdownButtonFormField<String>(
            key: ValueKey(
              'employee-${_employee ?? ''}-${_snapshot?.employees.length}',
            ),
            initialValue: _snapshot == null ? '' : (_employee ?? ''),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Employé'),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Tous les employés'),
              ),
              for (final e in _snapshot?.employees ?? <AdminEmployee>[])
                DropdownMenuItem(
                  value: e.id,
                  child: Text(e.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: _snapshot == null || _exporting
                ? null
                : (id) {
                    setState(() => _employee = id == '' ? null : id);
                    _remember();
                  },
          ),
        ),
        FilledButton.icon(
          onPressed: _loading || _exporting || _snapshot == null
              ? null
              : _export,
          icon: _exporting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.download_outlined),
          label: Text(_exporting ? 'Préparation…' : 'Exporter Excel'),
        ),
      ],
    ),
  );

  List<Widget> _attendance() {
    final snapshot = _snapshot!;
    final sessions = snapshot.sessions
        .where((s) => _employee == null || s.employeeId == _employee)
        .toList();
    final employees = snapshot.employees
        .where((e) => _employee == null || e.id == _employee)
        .toList();
    final total = AttendanceTotals.calculate(_month, sessions);
    return [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          _metric('Durée de présence', attendanceDuration(total.duration)),
          _metric('Sessions terminées', '${total.completed}'),
          _metric('À examiner', '${total.needingReview}'),
          _metric('Incomplètes', '${total.incomplete}'),
        ],
      ),
      const SizedBox(height: 16),
      const Text(
        'Heure de Montréal · Durées réparties sur le mois sélectionné. '
        'Sessions incomplètes et annulées exclues des totaux. '
        'Durées de présence, sans validation de paie.',
      ),
      const SizedBox(height: 24),
      Text(
        'Récapitulatif par employé',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 12),
      if (employees.isEmpty)
        const AdminMessage(message: 'Aucun employé à afficher.')
      else
        _table(
          ['Employé', 'Terminées', 'Présence', 'À examiner', 'Incomplètes'],
          [for (final e in employees) _summaryRow(e, sessions)],
        ),
      const SizedBox(height: 28),
      Text('Sessions du mois', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      if (sessions.isEmpty)
        const AdminMessage(message: 'Aucune session pour cette période.')
      else
        _table(
          [
            'Employé',
            'Entrée · Montréal',
            'Sortie · Montréal',
            'Présence ce mois',
            'État',
            'Examen',
            'Détails',
          ],
          [
            for (final row in sessions)
              DataRow(
                cells: [
                  DataCell(
                    Text(
                      snapshot.employees
                          .firstWhere((e) => e.id == row.employeeId)
                          .name,
                    ),
                  ),
                  DataCell(Text(_date(row.session.startedAt))),
                  DataCell(
                    Text(
                      row.session.endedAt == null
                          ? 'Incomplète'
                          : _date(row.session.endedAt!),
                    ),
                  ),
                  DataCell(
                    Text(
                      row.session.isActive ||
                              row.session.lifecycleStatus == 'voided'
                          ? 'Exclue'
                          : attendanceDuration(
                              _month.contribution(row.session),
                            ),
                    ),
                  ),
                  DataCell(Text(adminLabel(row.session.lifecycleStatus))),
                  DataCell(Text(adminLabel(row.session.reviewStatus!))),
                  DataCell(
                    TextButton(
                      onPressed: () => setState(() => _selected = row),
                      child: const Text('Voir'),
                    ),
                  ),
                ],
              ),
          ],
        ),
    ];
  }

  DataRow _summaryRow(AdminEmployee employee, List<AdminSession> sessions) {
    final totals = AttendanceTotals.calculate(
      _month,
      sessions.where((s) => s.employeeId == employee.id),
    );
    return DataRow(
      cells: [
        DataCell(Text(employee.name)),
        DataCell(Text('${totals.completed}')),
        DataCell(Text(attendanceDuration(totals.duration))),
        DataCell(Text('${totals.needingReview}')),
        DataCell(Text('${totals.incomplete}')),
      ],
    );
  }

  List<Widget> _employees() => [
    if (widget.employeeRepository != null)
      EmployeeManagementPanel(
        // Repositories change during reauthorization; private UI state belongs
        // to this administrator/company. The gate also resets on access loss.
        key: ValueKey((widget.user.companyId, widget.user.profileId)),
        repository: widget.employeeRepository!,
      )
    else ...[
      const Text(
        'Consultation des comptes employés. Les invitations et modifications seront disponibles ultérieurement.',
      ),
      const SizedBox(height: 20),
      if (_snapshot!.employees.isEmpty)
        const AdminMessage(message: 'Aucun employé à afficher.')
      else
        _table(
          ['Nom', 'Courriel', 'État du compte'],
          [
            for (final e in _snapshot!.employees)
              DataRow(
                cells: [
                  DataCell(Text(e.name)),
                  DataCell(SelectableText(e.email)),
                  DataCell(Text(employeeStatus(e.status))),
                ],
              ),
          ],
        ),
    ],
  ];

  Widget _metric(String title, String value) => SizedBox(
    width: 200,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.headlineMedium),
          ],
        ),
      ),
    ),
  );
  Widget _table(List<String> columns, List<DataRow> rows) => Card(
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowColor: const WidgetStatePropertyAll(Color(0xffe7eeef)),
        columns: columns.map((c) => DataColumn(label: Text(c))).toList(),
        rows: rows,
      ),
    ),
  );
  String _date(DateTime value) {
    final d = toBusinessTime(value);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }
}

class AdminMessage extends StatelessWidget {
  const AdminMessage({super.key, required this.message, this.onRetry});
  final String message;
  final VoidCallback? onRetry;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(liveRegion: true, child: Text(message)),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('Réessayer')),
          ],
        ],
      ),
    ),
  );
}
