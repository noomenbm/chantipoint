import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../android_foreground_location.dart';

const _channel = MethodChannel('chantipoint/geofence_field_test');

class GeofenceFieldTestPage extends StatefulWidget {
  const GeofenceFieldTestPage({super.key});

  @override
  State<GeofenceFieldTestPage> createState() => _GeofenceFieldTestPageState();
}

class _GeofenceFieldTestPageState extends State<GeofenceFieldTestPage>
    with WidgetsBindingObserver {
  Map<String, dynamic>? _summary;
  int _radius = 100;
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh(); // Inspection only. Never request a position or register here.
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_busy) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final raw = await _channel.invokeMethod<String>('status');
      final data = jsonDecode(raw!) as Map<String, dynamic>;
      if (mounted) setState(() => _summary = data);
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'État local indisponible. Aucun succès présumé.',
        );
      }
    }
  }

  Future<void> _action(String method) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      if (method == 'permission') {
        await const AndroidForegroundLocation().requestPermission();
      } else {
        await _channel.invokeMethod<Object?>(method, {'radius': _radius});
      }
    } on PlatformException catch (error) {
      if (mounted) setState(() => _message = fieldTestReason(error.code));
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Opération indisponible ou inconclusive.');
      }
    } finally {
      await _refresh();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Read at the click: callbacks may have arrived since the last view.
      final raw = await _channel.invokeMethod<String>('status');
      final data = jsonDecode(raw!) as Map<String, dynamic>;
      if (!mounted) return;
      setState(() => _summary = data);
      await Clipboard.setData(
        ClipboardData(text: const JsonEncoder.withIndent('  ').convert(data)),
      );
      if (mounted) {
        setState(
          () => _message = 'Résumé copié, sans coordonnées ni identités.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'Résumé indisponible; aucune copie effectuée.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _summary;
    final active = data?['registration_active_locally'] == true;
    final run = data?['run'] as Map? ?? {};
    final fix = data?['last_fix'] as Map? ?? {};
    final events = (data?['events'] as List? ?? []).cast<Map>();
    String yes(Object? value) => value == true ? 'oui' : 'non';
    return Scaffold(
      appBar: AppBar(title: const Text('Test de zone · développement')),
      body: SelectionArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Session fictive, preuves locales chiffrées. Aucun compte, '
              'pointage, envoi de position ou sortie automatique. '
              'Aucune surveillance ne démarre à l’ouverture.',
            ),
            const SizedBox(height: 12),
            Text(
              active
                  ? 'Enregistrement Android accepté · état local actif'
                  : 'Aucun enregistrement actif connu',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Text(
              'Cet état conservé ne garantit pas la livraison en arrière-plan. '
              'Après arrêt forcé, redémarrage du téléphone ou mise à jour : '
              'arrêter puis démarrer explicitement un nouveau test.',
            ),
            if (!active && data?['removal_confirmed'] != null)
              Text(
                data!['removal_confirmed'] == true
                    ? 'Retrait Android confirmé.'
                    : 'Retrait Android non confirmé; callbacks invalidés localement. Réessayer Arrêter.',
              ),
            if (data != null) ...[
              Text(
                'Position précise : ${yes(data['precise_permission'])} · '
                'Toujours autoriser : ${yes(data['background_permission'])}',
              ),
              Text(
                'Localisation activée : ${yes(data['location_services'])} · '
                'Notifications : ${yes(data['notification_permission'])}',
              ),
            ],
            const Text(
              '1. Autoriser la position précise pendant l’utilisation. '
              '2. Dans Réglages → Autorisations → Position, choisir '
              '« Toujours autoriser » et conserver la position précise. '
              'Les notifications sont facultatives; les événements restent lisibles ici.',
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _action('permission'),
                  child: const Text('Autoriser la position'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _action('settings'),
                  child: const Text('Réglages de cette application'),
                ),
              ],
            ),
            DropdownButtonFormField<int>(
              initialValue: _radius,
              decoration: const InputDecoration(
                labelText: 'Rayon du prochain test',
              ),
              items: [
                for (final radius in [100, 150])
                  DropdownMenuItem(value: radius, child: Text('$radius m')),
              ],
              onChanged: _busy || active
                  ? null
                  : (value) => setState(() => _radius = value!),
            ),
            Text(
              'Dernière mesure ponctuelle : '
              '${fix['accuracy_meters'] ?? '—'} m · '
              '${_time(fix['sample_time_millis'])}',
            ),
            if (fix['is_mock'] == true)
              const Text(
                'Position simulée : ce test ne prouve aucun déplacement physique.',
              ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _action('locate'),
                  child: const Text('Mesurer la précision GPS'),
                ),
                FilledButton(
                  onPressed: _busy || active || data == null
                      ? null
                      : () => _action('start'),
                  child: const Text('Démarrer le test ici (30 min)'),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : () => _action('stop'),
                  child: const Text('Arrêter et retirer la zone'),
                ),
              ],
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_message != null) Text(_message!),
            if (data?['problem'] != null)
              Text(fieldTestReason(data!['problem'] as String)),
            if (data?['last_failure'] != null)
              Text(fieldTestReason(data!['last_failure'] as String)),
            if (run.isNotEmpty) ...[
              Text(
                'Test : ${run['radius_meters']} m · '
                'précision au départ ${run['registration_accuracy_meters']} m',
              ),
              Text(
                'Début : ${_time(run['started_at_millis'])}\n'
                'Expiration maximale : ${_time(run['expires_at_millis'])}',
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'Après confirmation, appuyer sur Accueil, éteindre l’écran, '
              'dépasser nettement le rayon puis revenir au centre. '
              'Android peut livrer les événements avec plusieurs minutes de retard. '
              'Aucun callback ou une mesure incertaine : résultat inconclusif, '
              'jamais une preuve de présence ou de départ.',
            ),
            Text(
              'Événements du dernier test : ${events.length} (buffer local limité à 256)',
            ),
            if (!events.any((e) => e['source'] == 'platform_callback'))
              const Text('Aucun callback Android observé pour ce test.'),
            Text(
              'Callbacks Android : '
              '${events.where((e) => e['source'] == 'platform_callback' && e['observation_type'] == 'geofence_exit').length} EXIT · '
              '${events.where((e) => e['source'] == 'platform_callback' && e['observation_type'] == 'geofence_enter').length} ENTER. '
              'Une absence ne permet aucune conclusion.',
            ),
            for (final event in events) _EventDetails(event),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : _refresh,
                  child: const Text('Actualiser les résultats'),
                ),
                OutlinedButton(
                  onPressed: data == null || _busy ? null : _copy,
                  child: const Text('Copier le résumé sans coordonnées'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _time(Object? value) => value is int
    ? DateTime.fromMillisecondsSinceEpoch(value).toLocal().toIso8601String()
    : value?.toString() ?? '—';

String fieldTestReason(String reason) => switch (reason) {
  'precise_permission_missing' =>
    'Position précise refusée : résultat inconclusif.',
  'background_permission_missing' =>
    'Accès en arrière-plan manquant : choisir Toujours autoriser.',
  'location_services_disabled' =>
    'Activer la localisation du téléphone; aucun départ déduit.',
  'gps_inconclusive' => 'Position absente, trop ancienne ou imprécise (précision requise ≤ rayon/2). Réessayer dehors.',
  'registration_expired' =>
    'Test expiré ou téléphone redémarré; zone invalidée.',
  'registration_failed' =>
    'Android n’a pas confirmé l’enregistrement de la zone.',
  'acquisition_interrupted' || 'not_foreground' =>
    'Démarrage interrompu. Garder l’application ouverte pendant la mesure.',
  'already_active' => 'Arrêter le test actuel avant de recommencer.',
  _ => 'État technique : $reason. Résultat inconclusif.',
};

class _EventDetails extends StatelessWidget {
  const _EventDetails(this.event);
  final Map event;

  @override
  Widget build(BuildContext context) {
    final type = switch (event['observation_type']) {
      'geofence_exit' => 'EXIT · sortie',
      'geofence_enter' => 'ENTER · retour',
      'stopped' => 'Arrêt du test',
      'unavailable' => 'Indisponible / inconclusif',
      _ => 'Enregistrement',
    };
    final source = event['source'] == 'platform_callback'
        ? 'Callback Android${event['is_mock'] == true ? ' · position simulée' : ''}'
        : event['source'] == 'injected_test'
        ? 'Injection de test (pas un callback Android)'
        : 'Diagnostic système';
    final sample = DateTime.tryParse(
      event['device_observed_at'] as String? ?? '',
    );
    final received = DateTime.tryParse(
      event['callback_received_at'] as String? ?? '',
    );
    final delayed =
        sample != null &&
        received != null &&
        received.difference(sample) > const Duration(minutes: 2);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          '$type · $source\n'
          'Qualité : ${event['credible'] == true ? 'suffisante' : 'inconclusive / diagnostic'}'
          '${delayed ? ' · échantillon retardé de plus de 2 min' : ''}\n'
          'Échantillon : ${_time(event['device_observed_at'])}\n'
          'Réception : ${_time(event['callback_received_at'])}\n'
          'Traitement : ${_time(event['processed_at'])}\n'
          'Précision : ${event['accuracy_meters'] ?? '—'} m · ${event['reason_code']}',
        ),
      ),
    );
  }
}
