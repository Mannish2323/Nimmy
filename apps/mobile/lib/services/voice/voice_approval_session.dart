import '../../models/tool_action.dart';
import 'wake_phrase_parser.dart';

enum SpokenApprovalDecision { confirm, cancel, unrecognized, stale }

/// Created only by the explicit microphone inside an exact, visible review.
class VoiceApprovalSession {
  VoiceApprovalSession({required this.proposal, required this.ownerGeneration});
  final ToolProposal proposal;
  final int ownerGeneration;
  bool _consumed = false;
  final _parser = const WakePhraseParser();
  SpokenApprovalDecision interpret(
    String transcript, {
    required ToolProposal? currentProposal,
    required int currentOwnerGeneration,
  }) {
    if (_consumed ||
        !identical(currentProposal, proposal) ||
        ownerGeneration != currentOwnerGeneration) {
      return SpokenApprovalDecision.stale;
    }
    final decision =
        _parser.isNegative(transcript) || _parser.isCancellation(transcript)
        ? SpokenApprovalDecision.cancel
        : _parser.isAffirmative(transcript)
        ? SpokenApprovalDecision.confirm
        : SpokenApprovalDecision.unrecognized;
    if (decision != SpokenApprovalDecision.unrecognized) _consumed = true;
    return decision;
  }

  void cancel() => _consumed = true;
}
