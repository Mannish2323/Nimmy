import {
  ApiRequestError,
  executeToolProposal,
  fetchAgenda,
  prepareToolProposal,
  type NoteItem,
  type ToolExecuteResponse,
  type ToolProposal,
} from "./api.ts";

export interface NoteDraft {
  title: string;
  content: string;
}

export interface NoteReview {
  draft: NoteDraft;
  proposal: ToolProposal;
}

export async function fetchPaperNotes(): Promise<NoteItem[]> {
  const agenda = await fetchAgenda();
  if (!Array.isArray(agenda.notes) || agenda.notes.some((note) =>
    !note || typeof note.id !== "string" || !note.id.trim() ||
    typeof note.title !== "string" || typeof note.content !== "string" ||
    typeof note.created_at !== "string" || !Number.isFinite(Date.parse(note.created_at))
  )) {
    throw new ApiRequestError("invalid_notes", "The service returned unreadable notes. Retry loading your notes.");
  }
  return agenda.notes;
}

function assertNoteReview(review: NoteReview): void {
  const proposal = review.proposal;
  if (!proposal || proposal.tool_name !== "create_note" ||
      typeof proposal.request_id !== "string" || !proposal.request_id.trim() ||
      typeof proposal.arguments_hash !== "string" || !/^[0-9a-f]{64}$/.test(proposal.arguments_hash) ||
      proposal.execution_supported === false || proposal.requires_confirmation !== true ||
      !proposal.arguments || Object.keys(proposal.arguments).some((key) => key !== "title" && key !== "content") ||
      proposal.arguments.title !== review.draft.title || proposal.arguments.content !== review.draft.content) {
    throw new ApiRequestError("invalid_note_review", "The note review does not match your draft. Nothing was submitted for execution.");
  }
}

export async function preparePaperNote(input: NoteDraft): Promise<NoteReview> {
  const draft = { title: input.title.trim() || "Untitled Note", content: input.content.trim() };
  if (!draft.content) throw new ApiRequestError("invalid_note", "Write a note before requesting a review.");
  if (Array.from(draft.title).length > 500 || Array.from(draft.content).length > 20000) {
    throw new ApiRequestError("invalid_note", "Use at most 500 characters for the title and 20,000 for the note.");
  }
  const proposal = await prepareToolProposal("create_note", draft);
  const review = { draft, proposal };
  assertNoteReview(review);
  return review;
}

// Call only after the user reviews this exact snapshot and confirms Save.
export async function saveReviewedPaperNote(review: NoteReview): Promise<ToolExecuteResponse> {
  assertNoteReview(review);
  const result = await executeToolProposal({
    request_id: review.proposal.request_id,
    tool_name: "create_note",
    arguments: review.proposal.arguments,
    arguments_hash: review.proposal.arguments_hash,
    confirmed: true,
    source: "manual",
  });
  if (result.success && (result.request_id !== review.proposal.request_id ||
      result.tool_name !== "create_note" || typeof result.record_id !== "string" || !result.record_id.trim())) {
    throw new ApiRequestError("unconfirmed_note", "The service did not identify the saved note. Check your notes before retrying this review.");
  }
  return result;
}
