import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/models/tool_action.dart';
import 'package:nimmy/services/voice/speech_level_normalizer.dart';
import 'package:nimmy/services/voice/voice_approval_session.dart';

const proposal = ToolProposal(
  requestId: 'review-1',
  intent: NimmyIntent.createNote,
  toolName: 'create_note',
  input: CreateNoteInput(content: 'Reviewed note'),
  source: InteractionSource.voice,
  originalText: 'Save note',
);

void main() {
  for (final phrase in ['yes', 'haan', 'haan kar do', 'हाँ', 'Nimmy, yes']) {
    test('explicit approval accepts $phrase exactly once', () {
      final session = VoiceApprovalSession(
        proposal: proposal,
        ownerGeneration: 1,
      );
      expect(
        session.interpret(
          phrase,
          currentProposal: proposal,
          currentOwnerGeneration: 1,
        ),
        SpokenApprovalDecision.confirm,
      );
      expect(
        session.interpret(
          phrase,
          currentProposal: proposal,
          currentOwnerGeneration: 1,
        ),
        SpokenApprovalDecision.stale,
      );
    });
  }
  for (final phrase in ['no', 'nahi', 'nahi cancel', 'stop', 'नहीं']) {
    test('explicit approval rejects $phrase', () {
      final session = VoiceApprovalSession(
        proposal: proposal,
        ownerGeneration: 1,
      );
      expect(
        session.interpret(
          phrase,
          currentProposal: proposal,
          currentOwnerGeneration: 1,
        ),
        SpokenApprovalDecision.cancel,
      );
    });
  }
  test('proposal identity, owner change and cancellation revoke approval', () {
    const replacement = ToolProposal(
      requestId: 'review-1',
      intent: NimmyIntent.createNote,
      toolName: 'create_note',
      input: CreateNoteInput(content: 'Changed note'),
      source: InteractionSource.voice,
      originalText: 'Save note',
    );
    for (final current in <ToolProposal?>[null, replacement]) {
      final session = VoiceApprovalSession(
        proposal: proposal,
        ownerGeneration: 1,
      );
      expect(
        session.interpret(
          'yes',
          currentProposal: current,
          currentOwnerGeneration: 1,
        ),
        SpokenApprovalDecision.stale,
      );
    }
    final session = VoiceApprovalSession(
      proposal: proposal,
      ownerGeneration: 1,
    );
    expect(
      session.interpret(
        'yes',
        currentProposal: proposal,
        currentOwnerGeneration: 2,
      ),
      SpokenApprovalDecision.stale,
    );
    session.cancel();
    expect(
      session.interpret(
        'yes',
        currentProposal: proposal,
        currentOwnerGeneration: 1,
      ),
      SpokenApprovalDecision.stale,
    );
  });
  test('ambiguous approval is not authorization', () {
    final session = VoiceApprovalSession(
      proposal: proposal,
      ownerGeneration: 1,
    );
    expect(
      session.interpret(
        'yes but change the time',
        currentProposal: proposal,
        currentOwnerGeneration: 1,
      ),
      SpokenApprovalDecision.unrecognized,
    );
  });
  test('negative measured levels are relative, resettable and finite', () {
    final levels = SpeechLevelNormalizer();
    expect(levels.add(double.nan), isNull);
    expect(levels.add(double.infinity), isNull);
    expect(levels.add(-50), 0);
    expect(levels.add(-20), 1);
    expect(levels.add(-35), .5);
    levels.reset();
    expect(levels.add(-35), 0);
  });
}
