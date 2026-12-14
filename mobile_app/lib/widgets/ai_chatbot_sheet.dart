import 'package:flutter/material.dart';
import '../core/network/api_service.dart';
import '../core/theme/app_colors.dart';

class AiChatEntry {
  final String role; // 'user' | 'assistant'
  final String text;

  const AiChatEntry({
    required this.role,
    required this.text,
  });
}

class AiChatbotSheet extends StatefulWidget {
  final List<AiChatEntry> messages;
  final ApiService? apiService;
  final String? currentScreen;

  const AiChatbotSheet({
    super.key,
    required this.messages,
    this.apiService,
    this.currentScreen,
  });

  static Future<void> show(
    BuildContext context, {
    required List<AiChatEntry> messages,
    ApiService? apiService,
    String? currentScreen,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AiChatbotSheet(
        messages: messages,
        apiService: apiService,
        currentScreen: currentScreen,
      ),
    );
  }

  @override
  State<AiChatbotSheet> createState() => _AiChatbotSheetState();
}

class _AiChatbotSheetState extends State<AiChatbotSheet> {
  static const List<String> _quickPrompts = [
    'How does P2P transfer work?',
    'How to use Bulk Mode?',
    'Why is transfer stuck connecting?',
  ];

  late final ApiService _apiService = widget.apiService ?? ApiService();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isSending = false;
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? presetText]) async {
    final text = (presetText ?? _controller.text).trim();
    if (text.isEmpty || _isSending) return;

    final historyPayload = widget.messages
        .where((m) => m.text.trim().isNotEmpty)
        .skip(widget.messages.length > 10 ? widget.messages.length - 10 : 0)
        .map((m) => {'role': m.role, 'text': m.text})
        .toList();

    setState(() {
      widget.messages.add(AiChatEntry(role: 'user', text: text));
      if (presetText == null) _controller.clear();
      _errorText = null;
      _isSending = true;
    });
    _scrollToBottom();

    try {
      final reply = await _apiService.sendAiChatMessage(
        message: text,
        history: historyPayload,
        platform: 'android',
        screen: widget.currentScreen,
      );
      if (!mounted) return;
      setState(() {
        widget.messages.add(AiChatEntry(role: 'assistant', text: reply));
        _isSending = false;
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
      _scrollToBottom();
    }
  }

  void _clearChat() {
    setState(() {
      widget.messages.clear();
      _errorText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final screenHeight = MediaQuery.sizeOf(context).height;

    return Padding(
      padding: EdgeInsets.only(bottom: viewInsets.bottom),
      child: Container(
        height: screenHeight * 0.78,
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppColors.primary, Color(0xFF4F46E5)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.auto_awesome_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'DropLink AI Assistant',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'Powered by Google Gemini',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFDBEAFE),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _clearChat,
                      tooltip: 'Clear chat',
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      tooltip: 'Close',
                      icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                    ),
                  ],
                ),
              ),

              // Chat Messages
              Expanded(
                child: Container(
                  color: isDark ? AppColors.darkBackground : const Color(0xFFF8FAFC),
                  child: ListView(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(14),
                    children: [
                      _MessageBubble(
                        entry: const AiChatEntry(
                          role: 'assistant',
                          text:
                              "Hi! I'm DropLink AI (powered by Gemini). Ask me about sending files P2P, Bulk classroom sessions, Share IDs, or connection help.",
                        ),
                        isDark: isDark,
                      ),
                      if (widget.messages.isEmpty && !_isSending) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _quickPrompts
                              .map(
                                (prompt) => ActionChip(
                                  label: Text(
                                    prompt,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  backgroundColor: AppColors.primaryLight,
                                  side: const BorderSide(color: AppColors.primaryContainer),
                                  onPressed: () => _send(prompt),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      ...widget.messages.map(
                        (entry) => Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: _MessageBubble(entry: entry, isDark: isDark),
                        ),
                      ),
                      if (_isSending)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.all(Radius.circular(14)),
                              ),
                              child: Padding(
                                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                    SizedBox(width: 8),
                                    Text(
                                      'Thinking...',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.lightTextMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (_errorText != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.dangerContainer,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _errorText!,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.danger,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Input Bar
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : Colors.white,
                  border: Border(
                    top: BorderSide(
                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('ai_chat_input'),
                        controller: _controller,
                        enabled: !_isSending,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Ask DropLink AI...',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          filled: true,
                          fillColor: isDark ? AppColors.darkCard : const Color(0xFFF1F5F9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const Key('ai_chat_send_button'),
                      onPressed: _isSending ? null : () => _send(),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 19),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final AiChatEntry entry;
  final bool isDark;

  const _MessageBubble({
    required this.entry,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = entry.role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: isUser
                ? AppColors.primary
                : (isDark ? AppColors.darkCard : Colors.white),
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isUser ? 16 : 4),
              bottomRight: Radius.circular(isUser ? 4 : 16),
            ),
            border: isUser
                ? null
                : Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
          ),
          child: Text(
            entry.text,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: isUser
                  ? Colors.white
                  : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
            ),
          ),
        ),
      ),
    );
  }
}
