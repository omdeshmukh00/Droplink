"use client";

import React, { useState, useRef, useEffect } from 'react';
import { usePathname } from 'next/navigation';
import axios from 'axios';
import { Sparkles, Send, X, Bot, Trash2, Loader2, AlertCircle } from 'lucide-react';
import { getApiUrl } from '@/config/api';
import { useSystemStatus } from '@/hooks/useSystemStatus';

interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  text: string;
}

const QUICK_PROMPTS = [
  'How does P2P transfer work?',
  'How do I use Bulk Mode?',
  'Why is my transfer stuck connecting?',
  'Is DropLink private without login?',
];

const WELCOME_MESSAGE: ChatMessage = {
  id: 'welcome',
  role: 'assistant',
  text: "Hi! I'm DropLink AI (powered by Gemini). Ask me anything about sending files P2P, joining Bulk sessions, Share IDs, or fixing connection issues.",
};

export function AiChatbot() {
  const pathname = usePathname();
  const systemStatus = useSystemStatus();
  const [isOpen, setIsOpen] = useState(false);
  const [messages, setMessages] = useState<ChatMessage[]>([WELCOME_MESSAGE]);
  const [input, setInput] = useState('');
  const [isLoading, setIsLoading] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const scrollEndRef = useRef<HTMLDivElement | null>(null);
  const msgCounterRef = useRef(0);

  useEffect(() => {
    if (isOpen) {
      scrollEndRef.current?.scrollIntoView({ behavior: 'smooth' });
    }
  }, [messages, isLoading, isOpen]);

  const sendMessage = async (rawText?: string) => {
    const trimmed = (rawText ?? input).trim();
    if (!trimmed || isLoading || !systemStatus.aiEnabled) return;

    msgCounterRef.current += 1;
    const userMsg: ChatMessage = {
      id: `user_${msgCounterRef.current}`,
      role: 'user',
      text: trimmed,
    };

    const historyPayload = messages
      .filter((m) => m.id !== 'welcome')
      .slice(-10)
      .map((m) => ({ role: m.role, text: m.text }));

    setMessages((prev) => [...prev, userMsg]);
    if (!rawText) setInput('');
    setErrorMsg(null);
    setIsLoading(true);

    try {
      const apiUrl = getApiUrl();
      const res = await axios.post<{
        success: boolean;
        data?: { reply?: string; model?: string };
        message?: string;
      }>(
        `${apiUrl}/ai/chat`,
        {
          message: trimmed,
          history: historyPayload,
          context: {
            platform: 'web',
            screen: pathname || '/',
          },
        },
        { timeout: 25000 }
      );

      const replyText = res.data?.data?.reply?.trim();
      if (!res.data?.success || !replyText) {
        throw new Error(res.data?.message || 'Unable to get AI response');
      }

      msgCounterRef.current += 1;
      setMessages((prev) => [
        ...prev,
        {
          id: `assistant_${msgCounterRef.current}`,
          role: 'assistant',
          text: replyText,
        },
      ]);
    } catch (err: unknown) {
      const msg = axios.isAxiosError(err)
        ? err.response?.data?.message || err.message || 'Failed to contact DropLink AI.'
        : err instanceof Error
        ? err.message
        : 'Failed to contact DropLink AI.';
      setErrorMsg(msg);
    } finally {
      setIsLoading(false);
    }
  };

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    sendMessage();
  };

  const handleClear = () => {
    setMessages([WELCOME_MESSAGE]);
    setErrorMsg(null);
  };

  if (pathname?.startsWith('/admin')) {
    return null;
  }

  if (!isOpen) {
    if (!systemStatus.aiEnabled) {
      return null;
    }
    return (
      <button
        type="button"
        onClick={() => setIsOpen(true)}
        aria-label="Open DropLink AI Assistant"
        className="fixed bottom-5 right-5 z-50 inline-flex items-center gap-2 rounded-full bg-gradient-to-r from-blue-600 to-indigo-600 px-4 py-3 text-sm font-bold text-white shadow-lg shadow-blue-600/30 hover:from-blue-700 hover:to-indigo-700 active:scale-95 transition-all cursor-pointer"
      >
        <Sparkles className="w-4 h-4" />
        <span>Ask AI</span>
      </button>
    );
  }

  return (
    <div
      role="dialog"
      aria-label="DropLink AI Assistant"
      className="fixed bottom-4 right-4 z-50 flex flex-col w-[calc(100vw-2rem)] sm:w-[390px] h-[520px] max-h-[82vh] rounded-2xl bg-white border border-slate-200 shadow-2xl overflow-hidden"
    >
      {/* Header */}
      <div className="flex items-center justify-between px-4 py-3 bg-gradient-to-r from-blue-600 to-indigo-600 text-white shrink-0">
        <div className="flex items-center gap-2.5">
          <div className="w-8 h-8 rounded-xl bg-white/15 flex items-center justify-center">
            <Bot className="w-4 h-4 text-white" />
          </div>
          <div>
            <p className="text-sm font-extrabold leading-tight">DropLink AI</p>
            <p className="text-[11px] text-blue-100 leading-tight">Powered by Google Gemini</p>
          </div>
        </div>
        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={handleClear}
            title="Clear conversation"
            className="p-1.5 rounded-lg hover:bg-white/15 text-blue-100 hover:text-white transition-colors cursor-pointer"
          >
            <Trash2 className="w-4 h-4" />
          </button>
          <button
            type="button"
            onClick={() => setIsOpen(false)}
            aria-label="Close AI Assistant"
            className="p-1.5 rounded-lg hover:bg-white/15 text-blue-100 hover:text-white transition-colors cursor-pointer"
          >
            <X className="w-4 h-4" />
          </button>
        </div>
      </div>

      {/* Messages Area */}
      <div className="flex-1 overflow-y-auto p-3.5 space-y-3 bg-slate-50/70">
        {messages.map((msg) => {
          const isUser = msg.role === 'user';
          return (
            <div
              key={msg.id}
              className={`flex ${isUser ? 'justify-end' : 'justify-start'}`}
            >
              <div
                className={`max-w-[85%] rounded-2xl px-3.5 py-2.5 text-xs sm:text-[13px] leading-relaxed whitespace-pre-wrap ${
                  isUser
                    ? 'bg-blue-600 text-white rounded-br-sm shadow-xs'
                    : 'bg-white text-slate-800 border border-slate-200 rounded-bl-sm shadow-2xs'
                }`}
              >
                {msg.text}
              </div>
            </div>
          );
        })}

        {messages.length === 1 && !isLoading && systemStatus.aiEnabled && (
          <div className="pt-1 flex flex-wrap gap-1.5">
            {QUICK_PROMPTS.map((prompt) => (
              <button
                key={prompt}
                type="button"
                onClick={() => sendMessage(prompt)}
                className="text-left text-[11px] font-semibold px-2.5 py-1.5 rounded-xl bg-blue-50 hover:bg-blue-100 text-blue-700 border border-blue-200/80 transition-colors cursor-pointer"
              >
                {prompt}
              </button>
            ))}
          </div>
        )}

        {isLoading && (
          <div className="flex justify-start">
            <div className="inline-flex items-center gap-2 rounded-2xl rounded-bl-sm bg-white border border-slate-200 px-3.5 py-2.5 text-xs text-slate-500 shadow-2xs">
              <Loader2 className="w-3.5 h-3.5 animate-spin text-blue-600" />
              <span>Thinking...</span>
            </div>
          </div>
        )}

        {!systemStatus.aiEnabled && (
          <div className="flex items-start gap-2 rounded-xl bg-amber-50 border border-amber-200 px-3 py-2 text-xs text-amber-800">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-amber-600" />
            <span>DropLink AI Assistant is currently disabled by the administrator.</span>
          </div>
        )}

        {errorMsg && (
          <div className="flex items-start gap-2 rounded-xl bg-red-50 border border-red-200 px-3 py-2 text-xs text-red-700">
            <AlertCircle className="w-4 h-4 shrink-0 mt-0.5 text-red-500" />
            <span>{errorMsg}</span>
          </div>
        )}

        <div ref={scrollEndRef} />
      </div>

      {/* Input Bar */}
      <form
        onSubmit={handleSubmit}
        className="p-3 bg-white border-t border-slate-200 flex items-center gap-2 shrink-0"
      >
        <input
          type="text"
          value={input}
          onChange={(e) => setInput(e.target.value)}
          placeholder={
            systemStatus.aiEnabled ? 'Ask DropLink AI...' : 'DropLink AI disabled by admin'
          }
          maxLength={2000}
          disabled={isLoading || !systemStatus.aiEnabled}
          className="flex-1 rounded-xl border border-slate-300 bg-slate-50 px-3 py-2 text-xs sm:text-sm text-slate-900 placeholder:text-slate-400 focus:outline-none focus:border-blue-500 focus:bg-white transition-colors"
        />
        <button
          type="submit"
          disabled={!input.trim() || isLoading || !systemStatus.aiEnabled}
          aria-label="Send message"
          className="p-2.5 rounded-xl bg-blue-600 hover:bg-blue-700 disabled:opacity-40 disabled:cursor-not-allowed text-white transition-colors cursor-pointer shrink-0"
        >
          <Send className="w-4 h-4" />
        </button>
      </form>
    </div>
  );
}
