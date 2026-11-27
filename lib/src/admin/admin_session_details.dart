import 'package:flutter/material.dart';

import '../time/business_time.dart';
import 'admin_models.dart';
import 'admin_repository.dart';

/// Inline detail view belongs to the auth gate, so logout removes all its data.
class AdminSessionDetails extends StatefulWidget {
  const AdminSessionDetails({
    super.key,
    required this.employee,
    required this.session,
    required this.month,
    required this.repository,
    required this.onBack,
  });
  final AdminEmployee employee;
  final AdminSession session;
  final AdminMonth month;
  final AdminRepository repository;
  final VoidCallback onBack;
  @override
  State<AdminSessionDetails> createState() => _AdminSessionDetailsState();
}

class _AdminSessionDetailsState extends State<AdminSessionDetails> {
  List<AdminLocation>? _locations;
  bool _failed = false;
  int _request = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _failed = false;
      _locations = null;
    });
    try {
      final locations = await widget.repository.loadLocations(widget.session);
      if (mounted && request == _request && widget.repository.isCurrent) {
        setState(() => _locations = locations);
      }
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session.session;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: widget.onBack,
          icon: const Icon(Icons.chevron_left),
          label: const Text('Retour aux présences'),
        ),
        const SizedBox(height: 12),
        Text(
          'Détails de la session',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 20),
        _field('Employé', widget.employee.name),
        _field('Lieu', session.siteDescription ?? 'Non renseigné'),
        _field('Classification', adminLabel(session.locationContext)),
        _field('Entrée', formatBusinessTime(session.startedAt)),
        _field(
          'Sortie',
          session.endedAt == null
              ? 'Session incomplète'
              : formatBusinessTime(session.endedAt!),
        ),
        _field(
          'Durée totale de la session',
          session.endedAt == null
              ? 'Non comptabilisée'
              : attendanceDuration(
                  session.endedAt!.difference(session.startedAt),
                ),
        ),
        _field(
          'Présence comptabilisée ce mois',
          session.isActive || session.lifecycleStatus == 'voided'
              ? 'Exclue des totaux'
              : attendanceDuration(widget.month.contribution(session)),
        ),
        _field('État de la session', adminLabel(session.lifecycleStatus)),
        _field('État de l’examen', adminLabel(session.reviewStatus!)),
        _field('Surveillance', adminLabel(widget.session.monitoringStatus)),
        _field(
          'Note de l’employé',
          session.employeeNote == null || session.employeeNote!.isEmpty
              ? 'Aucune note'
              : session.employeeNote!,
        ),
        const SizedBox(height: 16),
        Text(
          'Localisations enregistrées',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        const Text(
          'Observations existantes du serveur. Aucune localisation n’est demandée à ce navigateur.',
        ),
        const SizedBox(height: 12),
        if (_failed) ...[
          Text(const AdminFailure().message),
          OutlinedButton(
            onPressed: _load,
            child: const Text('Réessayer les localisations'),
          ),
        ] else if (_locations == null)
          const CircularProgressIndicator()
        else if (_locations!.isEmpty)
          const Text('Aucune observation disponible.')
        else
          for (final location in _locations!)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        adminLabel(location.type),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(formatBusinessTime(location.receivedAt)),
                      Text(
                        'Source : ${adminLabel(location.provider ?? 'unknown')}',
                      ),
                      Text(
                        location.latitude == null
                            ? 'Coordonnées indisponibles'
                            : 'Coordonnées : ${location.latitude!.toStringAsFixed(6)}, ${location.longitude!.toStringAsFixed(6)}',
                      ),
                      Text(
                        location.accuracyMeters == null
                            ? 'Précision non renseignée'
                            : 'Précision annoncée : ${location.accuracyMeters!.toStringAsFixed(1)} m',
                      ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget _field(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        SelectableText(value),
      ],
    ),
  );
}
