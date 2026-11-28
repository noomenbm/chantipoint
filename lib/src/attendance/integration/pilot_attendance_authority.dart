import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../attendance_operation_transport.dart';
import '../journal/android_journal_storage.dart';
import '../journal/journal_command.dart';
import '../journal/journal_record.dart';
import '../journal/command_journal.dart';
import 'attendance_integration_guard.dart';

abstract interface class PilotInstallationEvidence {
  Future<void> ensure(JournalBinding binding);
  Future<void> verify(JournalBinding binding);
}

/// Local ownership only. Auth and the independently pinned deployment must be
/// validated by the authority BEFORE initialization may create keys/checkpoints.
final class AndroidPilotInstallation implements PilotInstallationEvidence {
  const AndroidPilotInstallation({
    this.operatorPublicKey = '',
    this.channel = const MethodChannel(AndroidJournalStorage.channelName),
  });
  final String
  operatorPublicKey; // Compatibility with existing signed installs.
  final MethodChannel channel;

  Future<void> _call(JournalBinding binding, {required bool initialize}) async {
    try {
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
        throw const FormatException();
      }
      final value = await channel.invokeMethod<Object?>(
        initialize
            ? 'initializePilotInstallationV1'
            : 'readPilotInstallationV1',
        {
          'api_version': 1,
          'binding': binding.toJson(),
          'operator_public_key': operatorPublicKey,
          if (initialize)
            'empty_record': Uint8List.fromList(
              JournalCodec.encode(
                JournalRecord.fromJson({
                  ...JournalRecord.absent(binding).toJson(),
                  'revision': 1,
                }),
              ),
            ),
        },
      );
      if (value is! Map ||
          value.length != 3 ||
          value['status'] != 'ready' ||
          !const {'pilot', 'development'}.contains(value['mode']) ||
          value['binding'] is! Map ||
          !JournalBinding.fromJson(
            Map<String, dynamic>.from(value['binding'] as Map),
          ).matches(binding)) {
        throw const FormatException();
      }
    } catch (_) {
      throw const AttendanceIntegrationFailure(PilotAttendanceAuthority.denied);
    }
  }

  @override
  Future<void> ensure(JournalBinding binding) =>
      _call(binding, initialize: true);
  @override
  Future<void> verify(JournalBinding binding) =>
      _call(binding, initialize: false);
}

/// No device-registration backend or credentials. Current employee authorization
/// comes from AttendanceAuthOwner; every admission checks fresh gate/epoch first.
final class PilotAttendanceAuthority implements AttendanceCutoverAuthority {
  PilotAttendanceAuthority({
    required this.installation,
    required this.isCurrent,
    required this.requireCapability,
  });
  final PilotInstallationEvidence installation;
  final bool Function(AttendanceOperationIdentity) isCurrent;
  final Future<void> Function(AttendanceOperationIdentity) requireCapability;
  AttendanceOperationIdentity? _approved;
  JournalBinding? _initialized;
  int _attempt = 0;
  static const denied =
      'Impossible de préparer le pointage sur cet appareil. Vérifiez votre accès '
      'et votre connexion. Si des données sont conservées pour un autre compte '
      'ou restent à vérifier, contactez votre administrateur. Les données restent intactes.';

  @override
  bool isApproved(AttendanceOperationIdentity identity) =>
      _approved != null &&
      _approved!.generation == identity.generation &&
      _approved!.binding.matches(identity.binding) &&
      isCurrent(identity);

  Future<void> verify(AttendanceOperationIdentity identity) async {
    final attempt = ++_attempt;
    _approved = null;
    void check() {
      if (attempt != _attempt || !isCurrent(identity)) {
        throw const FormatException();
      }
    }

    try {
      check();
      await requireCapability(identity);
      check();
      if (_initialized?.matches(identity.binding) != true) {
        await installation.ensure(identity.binding);
        check();
        _initialized = identity.binding;
      }
      await installation.verify(identity.binding);
      check();
      _approved = identity;
    } catch (_) {
      if (attempt == _attempt) _approved = null;
      throw const AttendanceIntegrationFailure(denied);
    }
  }
}
