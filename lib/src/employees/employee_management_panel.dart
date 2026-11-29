import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'employee_management_repository.dart';

class EmployeeManagementPanel extends StatefulWidget {
  const EmployeeManagementPanel({super.key, required this.repository});
  final EmployeeManagementRepository repository;
  @override
  State<EmployeeManagementPanel> createState() =>
      _EmployeeManagementPanelState();
}

class _EmployeeManagementPanelState extends State<EmployeeManagementPanel> {
  List<ManagedEmployee>? _employees;
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _number = TextEditingController();
  ManagedEmployee? _editing, _confirm;
  bool _adding = false, _busy = false, _loading = true;
  String? _error, _link, _statusAction;
  Map<String, Object?>? _pending;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant EmployeeManagementPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.repository, widget.repository)) {
      ++_generation;
      _busy = false;
      // The parent keys this panel by administrator/company and disposes it on
      // access loss. A fresh repository for the same authorization scope must
      // invalidate pending responses, not discard an already generated link.
      if (_employees == null || _loading) _load();
    }
  }

  @override
  void dispose() {
    ++_generation;
    _name.dispose();
    _email.dispose();
    _number.dispose();
    super.dispose();
  }

  bool _current(int generation, EmployeeManagementRepository repo) =>
      mounted &&
      generation == _generation &&
      identical(repo, widget.repository) &&
      repo.isCurrent;
  Future<void> _load() async {
    final generation = ++_generation, repo = widget.repository;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await repo.load();
      if (!_current(generation, repo)) return;
      setState(() {
        _employees = rows;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = e is EmployeeManagementFailure
            ? e.message
            : const EmployeeManagementFailure().message;
      });
    }
  }

  void _edit([ManagedEmployee? e]) {
    setState(() {
      _editing = e;
      _adding = e == null;
      _confirm = null;
      _pending = null;
      _error = null;
      _name.text = e?.name ?? '';
      _email.text = e?.email ?? '';
      _number.text = e?.number ?? '';
    });
  }

  Future<void> _cancel() async {
    setState(() {
      _adding = false;
      _editing = null;
      _confirm = null;
      _pending = null;
      _error = null;
    });
    await _load();
  }

  Future<void> _run(
    Future<String?> Function(EmployeeManagementRepository) action, {
    bool replacesLink = false,
  }) async {
    if (_busy || !widget.repository.isCurrent) return;
    final generation = ++_generation, repo = widget.repository;
    setState(() {
      _busy = true;
      _error = null;
      // Issuing a replacement can invalidate the previous ticket even when
      // the response is uncertain. Ordinary edits do not discard that link.
      if (replacesLink) _link = null;
    });
    try {
      final link = await action(repo);
      if (!_current(generation, repo)) return;
      setState(() {
        if (link != null) _link = link;
        _busy = false;
        _pending = null;
        _adding = false;
        _editing = null;
        _confirm = null;
      });
      await _load();
    } catch (e) {
      if (!_current(generation, repo)) return;
      setState(() {
        _busy = false;
        _error = e is EmployeeManagementFailure
            ? e.message
            : const EmployeeManagementFailure().message;
      });
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty ||
        _name.text.trim().runes.length > 200 ||
        _number.text.trim().runes.length > 64 ||
        (_adding &&
            (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                    .hasMatch(_email.text.trim()) ||
                _email.text.trim().length > 255))) {
      setState(
        () =>
            _error = const EmployeeManagementFailure('management_invalid')
                .message,
      );
      return;
    }
    if (_adding) {
      // Retain the exact creation payload on uncertain replies. The backend's
      // normalized email reservation resumes the same identity even after reload.
      _pending ??= {
        'display_name': _name.text.trim(),
        'email': _email.text.trim(),
        'employee_number': _number.text.trim(),
      };
      final pending = _pending!;
      await _run(
        (repo) => repo.invite(
          name: pending['display_name'] as String,
          email: pending['email'] as String,
          number: pending['employee_number'] as String,
        ),
        replacesLink: true,
      );
    } else if (_editing != null) {
      _pending ??= {
        'action': 'edit',
        'profile_id': _editing!.id,
        'request_id': employeeRequestId(),
        'display_name': _name.text.trim(),
        'employee_number': _number.text.trim(),
        'expected_updated_at': _editing!.updatedAt,
      };
      final pending = Map<String, Object?>.unmodifiable(_pending!);
      await _run((repo) async {
        await repo.change(pending);
        return null;
      });
    }
  }

  Future<void> _status() async {
    _pending ??= {
      'action': _statusAction,
      'profile_id': _confirm!.id,
      'request_id': employeeRequestId(),
    };
    final pending = Map<String, Object?>.unmodifiable(_pending!);
    await _run((repo) async {
      await repo.change(pending);
      return null;
    });
  }

  Future<void> _copy() async {
    if (!widget.repository.isCurrent || _link == null) return;
    try {
      await Clipboard.setData(ClipboardData(text: _link!));
    } catch (_) {
      if (mounted && widget.repository.isCurrent) {
        setState(
          () => _error = 'Copie impossible. Autorisez le presse-papiers dans votre navigateur, puis réessayez.',
        );
      }
      return;
    }
    if (mounted && widget.repository.isCurrent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Lien privé copié. Partagez-le uniquement avec cet employé.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = _adding || _editing != null;
    final locked = _busy || _pending != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy || editing || _confirm != null
                  ? null
                  : () => _edit(),
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Ajouter un employé'),
            ),
            OutlinedButton(
              onPressed: _busy || editing || _confirm != null ? null : _load,
              child: const Text('Actualiser les employés'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              _error!,
              key: const ValueKey('employee-management-error'),
            ),
          ),
        if (_link != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Invitation prête — lien privé à partager avec l’employé. Un nouveau lien remplace le précédent.',
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _copy,
                    icon: const Icon(Icons.copy),
                    label: const Text('Copier le lien d’invitation'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _link = null),
                    child: const Text('Masquer le lien'),
                  ),
                ],
              ),
            ),
          ),
        if (editing)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _adding ? 'Ajouter un employé' : 'Modifier l’employé',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _name,
                    enabled: !locked,
                    decoration: const InputDecoration(labelText: 'Nom complet'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _email,
                    enabled: !locked && _adding,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'Courriel',
                      helperText: _adding ? null : 'Courriel de connexion conservé. Sa modification nécessite une vérification distincte.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _number,
                    enabled: !locked,
                    decoration: const InputDecoration(
                      labelText: 'Numéro d’employé (facultatif)',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: Text(
                          _pending != null
                              ? 'Réessayer la même opération'
                              : _adding
                              ? 'Préparer l’invitation'
                              : 'Enregistrer',
                        ),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _cancel,
                        child: const Text('Annuler et actualiser'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (_confirm != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_statusAction == 'disable' ? 'Désactiver' : 'Réactiver'} ${_confirm!.name} ?',
                  ),
                  const Text(
                    'Avant une désactivation, terminez et synchronisez tout travail en cours. Les présences historiques et les données locales sont conservées; aucune session n’est fermée automatiquement.',
                  ),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton(
                        onPressed: _busy ? null : _status,
                        child: const Text('Confirmer'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : _cancel,
                        child: const Text('Annuler et actualiser'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (_loading || _busy) const LinearProgressIndicator(),
        if (_employees != null) ...[
          const SizedBox(height: 16),
          if (_employees!.isEmpty)
            const Text('Aucun employé à afficher.')
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Nom')),
                  DataColumn(label: Text('Courriel')),
                  DataColumn(label: Text('Numéro')),
                  DataColumn(label: Text('État')),
                  DataColumn(label: Text('Actions')),
                ],
                rows: [
                  for (final e in _employees!)
                    DataRow(
                      cells: [
                        DataCell(Text(e.name)),
                        DataCell(SelectableText(e.email)),
                        DataCell(Text(e.number ?? '—')),
                        DataCell(
                          Text(switch (e.status) {
                            'active' => 'Actif',
                            'invited' => 'Invité',
                            'disabled' => 'Désactivé',
                            _ => 'Archivé',
                          }),
                        ),
                        DataCell(
                          e.isAdministrator
                              ? const Text('Administrateur — compte protégé')
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (e.status != 'archived')
                                      TextButton(
                                        onPressed:
                                            _busy || editing || _confirm != null
                                            ? null
                                            : () => _edit(e),
                                        child: const Text('Modifier'),
                                      ),
                                    if (e.status == 'active' ||
                                        e.status == 'invited' ||
                                        e.status == 'disabled')
                                      TextButton(
                                        onPressed:
                                            _busy || editing || _confirm != null
                                            ? null
                                            : () => setState(() {
                                                _confirm = e;
                                                _statusAction =
                                                    e.status == 'disabled'
                                                    ? 'reactivate'
                                                    : 'disable';
                                                _pending = null;
                                                _error = null;
                                              }),
                                        child: Text(
                                          e.status == 'disabled'
                                              ? 'Réactiver'
                                              : 'Désactiver',
                                        ),
                                      ),
                                    if (e.status == 'invited' &&
                                        e.managedInvitation)
                                      TextButton(
                                        onPressed:
                                            _busy || editing || _confirm != null
                                            ? null
                                            : () => _run(
                                                (repo) => repo.reissue(e.id),
                                                replacesLink: true,
                                              ),
                                        child: const Text('Renouveler le lien'),
                                      ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
