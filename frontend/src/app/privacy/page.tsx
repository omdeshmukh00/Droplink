import React from 'react';
import { Container } from '@/components/Container';
import {
  ShieldCheck,
  Wifi,
  ServerOff,
  UserX,
  EyeOff,
  Lock,
  Share2,
  Radio,
  ArrowLeftRight,
  ZapOff,
} from 'lucide-react';

export default function PrivacyPage() {
  const pillars = [
    {
      icon: <Wifi className="w-5 h-5 text-blue-600" />,
      bg: 'bg-blue-100/70',
      title: 'Direct Peer-to-Peer',
      desc: 'Files stream directly between sender and receiver over WebRTC DataChannels.',
    },
    {
      icon: <ServerOff className="w-5 h-5 text-emerald-600" />,
      bg: 'bg-emerald-100/70',
      title: 'No Temporary Server',
      desc: 'Your shared files never sit on a temporary backend server during P2P transfers.',
    },
    {
      icon: <UserX className="w-5 h-5 text-purple-600" />,
      bg: 'bg-purple-100/70',
      title: 'No Accounts',
      desc: 'DropLink does not require sign-ups or logins. Stay anonymous across Web and Android.',
    },
    {
      icon: <EyeOff className="w-5 h-5 text-amber-600" />,
      bg: 'bg-amber-100/70',
      title: 'No Data Harvesting',
      desc: 'We never inspect, index, or sell your personal files or transfer contents.',
    },
    {
      icon: <Lock className="w-5 h-5 text-teal-600" />,
      bg: 'bg-teal-100/70',
      title: 'DTLS Encrypted',
      desc: 'Every WebRTC channel is encrypted end-to-end in transit using DTLS.',
    },
  ];

  return (
    <Container maxWidth="7xl" className="px-0 py-3 sm:py-6 space-y-5 sm:space-y-6">
      {/* 1. Top Header */}
      <div className="text-center space-y-2 pt-2 pb-1 max-w-2xl mx-auto">
        <div className="w-12 h-12 rounded-full bg-blue-100/80 text-blue-600 flex items-center justify-center mx-auto mb-3 shadow-xs border border-blue-200/60">
          <ShieldCheck className="w-6 h-6" />
        </div>
        <h1 className="text-3xl sm:text-4xl font-extrabold text-slate-900 tracking-tight">
          Your Privacy Matters
        </h1>
        <p className="text-xs sm:text-sm text-slate-500 font-medium leading-relaxed">
          DropLink runs directly on peer-to-peer WebRTC DataChannels.<br />
          No temporary file servers hold your transfers—only lightweight signaling coordinates the link.
        </p>
      </div>

      {/* 2. Section 1: 5 Pillar Cards Grid */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-3.5 sm:gap-4">
        {pillars.map((item, idx) => (
          <div
            key={idx}
            className="bg-[#FCFBFE] rounded-2xl p-4 sm:p-5 border border-slate-200/80 shadow-2xs hover:shadow-xs hover:border-blue-300 transition-all flex flex-col items-center text-center group"
          >
            <div className={`w-11 h-11 ${item.bg} rounded-full flex items-center justify-center mb-3.5 group-hover:scale-110 transition-transform`}>
              {item.icon}
            </div>
            <h3 className="text-sm font-bold text-slate-900 mb-1.5">{item.title}</h3>
            <p className="text-xs text-slate-500 leading-relaxed">{item.desc}</p>
          </div>
        ))}
      </div>

      {/* 3. Section 2: "How Direct WebRTC Transfer Works" Card */}
      <div className="bg-[#FCFBFE] rounded-2xl sm:rounded-3xl p-6 sm:p-8 border border-slate-200/80 shadow-xs relative">
        {/* Center Header with Horizontal Divider Line */}
        <div className="relative flex items-center justify-center mb-8 sm:mb-10">
          <div className="w-full border-t border-slate-200/80" />
          <span className="bg-[#FCFBFE] px-4 text-sm font-bold text-slate-900 absolute">
            How Direct WebRTC Transfer Works
          </span>
        </div>

        {/* 4-Step Pipeline Flow */}
        <div className="grid grid-cols-1 md:grid-cols-4 gap-6 md:gap-4 relative">
          {/* Step 1 */}
          <div className="flex flex-col items-center text-center space-y-2 relative group">
            <div className="w-12 h-12 rounded-full bg-blue-100/80 text-blue-600 flex items-center justify-center mb-1 group-hover:scale-110 transition-transform">
              <Share2 className="w-5 h-5" />
            </div>
            <h4 className="text-sm font-bold text-slate-900">1. Select &amp; Pair</h4>
            <p className="text-xs text-slate-500 max-w-[200px] leading-relaxed">
              Select files on your device to generate a short-lived Share ID and QR code.
            </p>
            <div className="hidden md:block absolute top-6 -right-6 w-12 text-slate-300">
              <svg viewBox="0 0 40 12" fill="none" className="w-full h-auto">
                <path d="M0 6H32M32 6L26 1M32 6L26 11" stroke="#CBD5E1" strokeWidth="1.5" strokeDasharray="3 3" />
              </svg>
            </div>
          </div>

          {/* Step 2 */}
          <div className="flex flex-col items-center text-center space-y-2 relative group">
            <div className="w-12 h-12 rounded-full bg-emerald-100/80 text-emerald-600 flex items-center justify-center mb-1 group-hover:scale-110 transition-transform">
              <Radio className="w-5 h-5" />
            </div>
            <h4 className="text-sm font-bold text-slate-900">2. P2P Signaling</h4>
            <p className="text-xs text-slate-500 max-w-[200px] leading-relaxed">
              Socket.IO exchanges connection handshakes only—never your actual files.
            </p>
            <div className="hidden md:block absolute top-6 -right-6 w-12 text-slate-300">
              <svg viewBox="0 0 40 12" fill="none" className="w-full h-auto">
                <path d="M0 6H32M32 6L26 1M32 6L26 11" stroke="#CBD5E1" strokeWidth="1.5" strokeDasharray="3 3" />
              </svg>
            </div>
          </div>

          {/* Step 3 */}
          <div className="flex flex-col items-center text-center space-y-2 relative group">
            <div className="w-12 h-12 rounded-full bg-purple-100/80 text-purple-600 flex items-center justify-center mb-1 group-hover:scale-110 transition-transform">
              <ArrowLeftRight className="w-5 h-5" />
            </div>
            <h4 className="text-sm font-bold text-slate-900">3. Direct Stream</h4>
            <p className="text-xs text-slate-500 max-w-[200px] leading-relaxed">
              Bytes stream directly between peers over a DTLS-encrypted WebRTC DataChannel.
            </p>
            <div className="hidden md:block absolute top-6 -right-6 w-12 text-slate-300">
              <svg viewBox="0 0 40 12" fill="none" className="w-full h-auto">
                <path d="M0 6H32M32 6L26 1M32 6L26 11" stroke="#CBD5E1" strokeWidth="1.5" strokeDasharray="3 3" />
              </svg>
            </div>
          </div>

          {/* Step 4 */}
          <div className="flex flex-col items-center text-center space-y-2 group">
            <div className="w-12 h-12 rounded-full bg-amber-100/80 text-amber-600 flex items-center justify-center mb-1 group-hover:scale-110 transition-transform">
              <ZapOff className="w-5 h-5" />
            </div>
            <h4 className="text-sm font-bold text-slate-900">4. Session Closes Cleanly</h4>
            <p className="text-xs text-slate-500 max-w-[200px] leading-relaxed">
              Once complete or closed, ephemeral pairing tokens expire with zero files left on servers.
            </p>
          </div>
        </div>
      </div>

      {/* 4. Section 3: Bottom Dual Cards */}
      <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
        <div className="lg:col-span-6 bg-blue-50/70 border border-blue-100 rounded-2xl p-4 sm:p-5 flex items-center gap-4 shadow-2xs">
          <div className="w-10 h-10 bg-white text-blue-600 rounded-xl flex items-center justify-center shrink-0 border border-blue-100 shadow-xs">
            <Lock className="w-5 h-5" />
          </div>
          <div className="space-y-0.5">
            <h4 className="text-xs sm:text-sm font-bold text-blue-600">Our Commitment</h4>
            <p className="text-xs sm:text-sm text-slate-600 leading-relaxed">
              Files stay strictly between you and your recipient—fast, direct, and without intermediate file servers.
            </p>
          </div>
        </div>

        <div className="lg:col-span-6 bg-emerald-50/70 border border-emerald-100 rounded-2xl p-4 sm:p-5 flex items-center gap-4 shadow-2xs">
          <div className="w-10 h-10 bg-white text-emerald-600 rounded-xl flex items-center justify-center shrink-0 border border-emerald-100 shadow-xs">
            <ShieldCheck className="w-5 h-5" />
          </div>
          <div className="space-y-0.5">
            <h4 className="text-xs sm:text-sm font-bold text-emerald-700">Encrypted Peer Transport</h4>
            <p className="text-xs sm:text-sm text-slate-600 leading-relaxed">
              WebRTC DTLS transport encryption and active pairing verification ensure only authorized connected peers receive your files.
            </p>
          </div>
        </div>
      </div>

      {/* 5. Footer Caption */}
      <div className="text-center pt-2">
        <p className="text-xs text-slate-400 font-medium inline-flex items-center gap-1.5">
          <Lock className="w-3.5 h-3.5" />
          Direct. Encrypted. Zero Temporary Storage. That&apos;s DropLink.
        </p>
      </div>
    </Container>
  );
}
