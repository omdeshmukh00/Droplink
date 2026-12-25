"use client";

import React from 'react';
import Link from 'next/link';
import { Container } from '@/components/Container';
import { Wrench, ArrowLeft } from 'lucide-react';

interface MaintenanceNoticeProps {
  modeLabel: string;
  message?: string;
}

export function MaintenanceNotice({ modeLabel, message }: MaintenanceNoticeProps) {
  return (
    <Container maxWidth="2xl" className="py-12">
      <div className="bg-white rounded-3xl border border-amber-200 shadow-lg p-8 sm:p-10 text-center space-y-5">
        <div className="w-16 h-16 rounded-2xl bg-amber-100 text-amber-600 flex items-center justify-center mx-auto border border-amber-200">
          <Wrench className="w-8 h-8" />
        </div>
        <div className="space-y-2">
          <span className="inline-flex items-center px-3 py-1 rounded-full bg-amber-100 text-amber-800 text-xs font-extrabold uppercase tracking-wider">
            Maintenance Mode Active
          </span>
          <h1 className="text-2xl sm:text-3xl font-extrabold text-slate-900">
            {modeLabel} is Temporarily Disabled
          </h1>
          <p className="text-sm text-slate-600 max-w-md mx-auto leading-relaxed">
            {message ||
              'This DropLink module is temporarily under maintenance by the administrator. Please try again later.'}
          </p>
        </div>
        <div>
          <Link
            href="/"
            className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-sm font-bold transition-colors"
          >
            <ArrowLeft className="w-4 h-4" />
            <span>Back to Home</span>
          </Link>
        </div>
      </div>
    </Container>
  );
}
