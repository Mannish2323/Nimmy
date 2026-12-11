import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/state/nimmy_controller.dart';
import '../../models/memory.dart';

/// 📜 Neat & Clean Tactile Paper Notes & Journal UI
/// Designed with warm parchment tones, ruled margins, clean editorial typography,
/// and organic paper card presentation.
class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key});

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  String _selectedTag = 'All';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openCreateNoteSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const _PaperNoteEditorSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<NimmyController>();
    final notes = controller.memories.where((m) {
      final matchesSearch =
          _searchController.text.trim().isEmpty ||
          m.content.toLowerCase().contains(
            _searchController.text.toLowerCase(),
          );
      if (!matchesSearch) return false;
      if (_selectedTag == 'All') return true;
      if (_selectedTag == 'Journal') return m.category == MemoryCategory.note;
      if (_selectedTag == 'Decisions') {
        return m.category == MemoryCategory.decision;
      }
      return true;
    }).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF7F4EE), // Warm parchment backdrop
      appBar: AppBar(
        backgroundColor: const Color(0xFFF7F4EE),
        elevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: Color(0xFF292524)),
        title: Row(
          children: [
            const Text('📜', style: TextStyle(fontSize: 22)),
            const SizedBox(width: 8),
            Text(
              'Paper Journal',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontFamily: 'serif',
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1C1917),
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'New Parchment Note',
            onPressed: () => _openCreateNoteSheet(context),
            icon: const Icon(
              Icons.edit_note_rounded,
              size: 28,
              color: Color(0xFF44403C),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Search and Category Pills
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF292524)
                              .withValues(alpha: 0.06),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(
                        color: Color(0xFF1C1917),
                        fontSize: 15,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Search through your writings…',
                        hintStyle: TextStyle(
                          color: const Color(0xFF78716C).withValues(alpha: 0.7),
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: Color(0xFF78716C),
                        ),
                        border: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ['All', 'Journal', 'Decisions'].map((tag) {
                        final selected = _selectedTag == tag;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(tag),
                            selected: selected,
                            onSelected: (_) =>
                                setState(() => _selectedTag = tag),
                            backgroundColor: Colors.white,
                            selectedColor: const Color(0xFFE7E1D4),
                            labelStyle: TextStyle(
                              color: selected
                                  ? const Color(0xFF1C1917)
                                  : const Color(0xFF78716C),
                              fontWeight: selected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              fontSize: 13,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                              side: BorderSide(
                                color: selected
                                    ? const Color(0xFFD6CEBF)
                                    : const Color(0xFFE7E5E4),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),

            // Notes List with Ruled Paper Styling
            Expanded(
              child: notes.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('📜', style: TextStyle(fontSize: 48)),
                          const SizedBox(height: 14),
                          Text(
                            'Your parchment is clear',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  fontFamily: 'serif',
                                  color: const Color(0xFF44403C),
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Tap the quill above or say “Nimmy, note this…”',
                            style: TextStyle(
                              color: Color(0xFF78716C),
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      itemCount: notes.length,
                      itemBuilder: (context, index) {
                        final note = notes[index];
                        return _PaperNoteCard(note: note);
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF292524),
        foregroundColor: const Color(0xFFFDFBF7),
        elevation: 4,
        onPressed: () => _openCreateNoteSheet(context),
        icon: const Text('✒️', style: TextStyle(fontSize: 16)),
        label: const Text(
          'Write Note',
          style: TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.3),
        ),
      ),
    );
  }
}

class _PaperNoteCard extends StatelessWidget {
  const _PaperNoteCard({required this.note});

  final NimmyMemory note;

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('EEEE, MMM d • h:mm a');
    final formattedDate = dateFormat.format(note.createdAt.toLocal());

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9), // Linen ivory
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF292524).withValues(alpha: 0.08),
            blurRadius: 8,
            offset: const Offset(1, 3),
          ),
        ],
        border: Border.all(color: const Color(0xFFEBE6DC)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CustomPaint(
          painter: const _RuledPaperPainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 16, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF4EFEA),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0xFFE0D8CB)),
                      ),
                      child: Text(
                        note.category.name.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: Color(0xFF78716C),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      formattedDate,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFFA8A29E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  note.content,
                  style: const TextStyle(
                    fontFamily: 'serif',
                    fontSize: 16,
                    height: 1.5,
                    color: Color(0xFF1C1917),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RuledPaperPainter extends CustomPainter {
  const _RuledPaperPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle red margin line on the left
    final marginPaint = Paint()
      ..color = const Color(0xFFEF4444).withValues(alpha: 0.18)
      ..strokeWidth = 1.0;
    canvas.drawLine(const Offset(22, 0), Offset(22, size.height), marginPaint);

    // Light ruled notebook lines
    final linePaint = Paint()
      ..color = const Color(0xFF60A5FA).withValues(alpha: 0.08)
      ..strokeWidth = 0.8;

    const lineHeight = 24.0;
    var y = lineHeight;
    while (y < size.height) {
      canvas.drawLine(Offset(22, y), Offset(size.width, y), linePaint);
      y += lineHeight;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PaperNoteEditorSheet extends StatefulWidget {
  const _PaperNoteEditorSheet();

  @override
  State<_PaperNoteEditorSheet> createState() => _PaperNoteEditorSheetState();
}

class _PaperNoteEditorSheetState extends State<_PaperNoteEditorSheet> {
  final _contentController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final text = _contentController.text.trim();
    if (text.isEmpty) {
      setState(() => _error = 'Write a note before saving.');
      return;
    }
    final controller = context.read<NimmyController>();
    final generation = controller.sessionGeneration;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await controller.saveNote(text);
      if (!mounted) return;
      if (!controller.sessionActive ||
          controller.sessionGeneration != generation ||
          !identical(context.read<NimmyController>(), controller)) {
        setState(
          () => _error =
              'Your owner session changed. The save could not be confirmed.',
        );
        return;
      }
      if (result?.success != true) {
        setState(
          () => _error = result?.message ?? 'The note could not be confirmed. Your draft is still here; check your notes before retrying.',
        );
        return;
      }
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'The note could not be confirmed. Your draft is still here; check your notes before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return PopScope(
      canPop: !_saving,
      child: Container(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
        decoration: const BoxDecoration(
          color: Color(0xFFFDFBF7),
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: [
            BoxShadow(
              color: Color(0x2A000000),
              blurRadius: 20,
              offset: Offset(0, -4),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('📜', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'New Note',
                      style: TextStyle(
                        fontFamily: 'serif',
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1C1917),
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    tooltip: 'Close note draft',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _saving ? null : _save,
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFF292524),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
                  child: Text(_saving ? 'Saving…' : 'Save Note'),
                ),
              ),
              const SizedBox(height: 14),
              if (_error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    key: const Key('note-save-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              TextField(
                key: const Key('note-content'),
                controller: _contentController,
                readOnly: _saving,
                autofocus: true,
                maxLines: 6,
                style: const TextStyle(
                  fontFamily: 'serif',
                  fontSize: 16,
                  height: 1.5,
                  color: Color(0xFF1C1917),
                ),
                decoration: InputDecoration(
                  hintText: 'Pour your thoughts onto the page…',
                  hintStyle: TextStyle(
                    color: const Color(0xFF78716C).withValues(alpha: 0.6),
                  ),
                  border: InputBorder.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
