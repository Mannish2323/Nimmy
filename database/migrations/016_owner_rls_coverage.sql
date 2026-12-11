-- Complete owner isolation for legacy product/intelligence tables.
-- Ownership is users.auth_id = auth.uid(), through migration 015's predicate;
-- users.id and the authenticated subject UUID are not interchangeable.
-- This changes database policies only. It does not enable cloud sync, workers,
-- storage-bucket access, or privileged service-role enforcement.

ALTER TABLE public.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tasks ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.calendar_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.recordings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transcripts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.automations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.memory_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.feedback_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.corrections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.audit_events ENABLE ROW LEVEL SECURITY;

CREATE POLICY projects_owner_access ON public.projects
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (public.owns_nimmy_user(user_id));

-- Separate commands are necessary for self-referencing parents: the parent
-- SELECT must use an owner-only policy without recursive WITH CHECK subqueries.
CREATE POLICY tasks_select_own ON public.tasks
    FOR SELECT TO authenticated
    USING (public.owns_nimmy_user(user_id));

CREATE POLICY tasks_insert_own ON public.tasks
    FOR INSERT TO authenticated
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND (project_id IS NULL OR EXISTS (
            SELECT 1 FROM public.projects parent
            WHERE parent.id = tasks.project_id AND parent.user_id = tasks.user_id
        ))
        AND (parent_task_id IS NULL OR EXISTS (
            SELECT 1 FROM public.tasks parent
            WHERE parent.id = tasks.parent_task_id AND parent.user_id = tasks.user_id
        ))
    );

CREATE POLICY tasks_update_own ON public.tasks
    FOR UPDATE TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND (project_id IS NULL OR EXISTS (
            SELECT 1 FROM public.projects parent
            WHERE parent.id = tasks.project_id AND parent.user_id = tasks.user_id
        ))
        AND (parent_task_id IS NULL OR EXISTS (
            SELECT 1 FROM public.tasks parent
            WHERE parent.id = tasks.parent_task_id AND parent.user_id = tasks.user_id
        ))
    );

CREATE POLICY tasks_delete_own ON public.tasks
    FOR DELETE TO authenticated
    USING (public.owns_nimmy_user(user_id));

CREATE POLICY calendar_events_owner_access ON public.calendar_events
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND (task_id IS NULL OR EXISTS (
            SELECT 1 FROM public.tasks parent
            WHERE parent.id = calendar_events.task_id AND parent.user_id = calendar_events.user_id
        ))
    );

CREATE POLICY notes_owner_access ON public.notes
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND (project_id IS NULL OR EXISTS (
            SELECT 1 FROM public.projects parent
            WHERE parent.id = notes.project_id AND parent.user_id = notes.user_id
        ))
    );

CREATE POLICY recordings_owner_access ON public.recordings
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (public.owns_nimmy_user(user_id));

CREATE POLICY transcripts_owner_access ON public.transcripts
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND EXISTS (
            SELECT 1 FROM public.recordings parent
            WHERE parent.id = transcripts.recording_id AND parent.user_id = transcripts.user_id
        )
    );

CREATE POLICY ai_conversations_owner_access ON public.ai_conversations
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (public.owns_nimmy_user(user_id));

CREATE POLICY messages_owner_access ON public.messages
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND EXISTS (
            SELECT 1 FROM public.ai_conversations parent
            WHERE parent.id = messages.conversation_id AND parent.user_id = messages.user_id
        )
    );

CREATE POLICY automations_owner_access ON public.automations
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (public.owns_nimmy_user(user_id));

CREATE POLICY memory_items_select_own ON public.memory_items
    FOR SELECT TO authenticated
    USING (public.owns_nimmy_user(user_id));

CREATE POLICY memory_items_insert_own ON public.memory_items
    FOR INSERT TO authenticated
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND (superseded_by IS NULL OR EXISTS (
            SELECT 1 FROM public.memory_items parent
            WHERE parent.id = memory_items.superseded_by AND parent.user_id = memory_items.user_id
        ))
    );

CREATE POLICY memory_items_update_own ON public.memory_items
    FOR UPDATE TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (
        public.owns_nimmy_user(user_id)
        AND (superseded_by IS NULL OR EXISTS (
            SELECT 1 FROM public.memory_items parent
            WHERE parent.id = memory_items.superseded_by AND parent.user_id = memory_items.user_id
        ))
    );

CREATE POLICY memory_items_delete_own ON public.memory_items
    FOR DELETE TO authenticated
    USING (public.owns_nimmy_user(user_id));

CREATE POLICY feedback_events_owner_access ON public.feedback_events
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (public.owns_nimmy_user(user_id));

CREATE POLICY corrections_owner_access ON public.corrections
    FOR ALL TO authenticated
    USING (public.owns_nimmy_user(user_id))
    WITH CHECK (public.owns_nimmy_user(user_id));

-- Match audit_logs: authenticated callers may append and read their own
-- reports, but cannot rewrite/delete audit history. A report is not proof of
-- externally verified execution.
CREATE POLICY audit_events_select_own ON public.audit_events
    FOR SELECT TO authenticated
    USING (public.owns_nimmy_user(user_id));

CREATE POLICY audit_events_insert_own ON public.audit_events
    FOR INSERT TO authenticated
    WITH CHECK (public.owns_nimmy_user(user_id));

-- The earlier reminder policies already check row ownership. This restrictive
-- write check also prevents linking an owned reminder to another user's data.
CREATE POLICY reminders_parent_owner_guard ON public.reminders
    AS RESTRICTIVE FOR ALL TO authenticated
    USING (TRUE)
    WITH CHECK (
        (task_id IS NULL OR EXISTS (
            SELECT 1 FROM public.tasks parent
            WHERE parent.id = reminders.task_id AND parent.user_id = reminders.user_id
        ))
        AND (event_id IS NULL OR EXISTS (
            SELECT 1 FROM public.calendar_events parent
            WHERE parent.id = reminders.event_id AND parent.user_id = reminders.user_id
        ))
    );
