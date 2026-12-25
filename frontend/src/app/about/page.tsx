import React from 'react';
import Image from 'next/image';
import { Container } from '@/components/Container';
import {
  Scissors,
  Globe,
  Shield,
  Clock,
  Zap,
  Lock,
  ShieldCheck,
  Code2,
  ExternalLink,
} from 'lucide-react';

const GithubSocialIcon = ({ className = 'w-4 h-4' }: { className?: string }) => (
  <svg className={className} fill="currentColor" viewBox="0 0 24 24" aria-hidden="true">
    <path
      fillRule="evenodd"
      d="M12 2C6.477 2 2 6.484 2 12.017c0 4.425 2.865 8.18 6.839 9.504.5.092.682-.217.682-.483 0-.237-.008-.868-.013-1.703-2.782.605-3.369-1.343-3.369-1.343-.454-1.158-1.11-1.466-1.11-1.466-.908-.62.069-.608.069-.608 1.003.07 1.53 1.032 1.53 1.032.892 1.53 2.341 1.088 2.91.832.092-.647.35-1.088.636-1.338-2.22-.253-4.555-1.113-4.555-4.951 0-1.093.39-1.988 1.029-2.688-.103-.253-.446-1.272.098-2.65 0 0 .84-.27 2.75 1.026A9.564 9.564 0 0112 6.844c.85.004 1.705.115 2.504.337 1.909-1.296 2.747-1.027 2.747-1.027.546 1.379.202 2.398.1 2.651.64.7 1.028 1.595 1.028 2.688 0 3.848-2.339 4.695-4.566 4.943.359.309.678.92.678 1.855 0 1.338-.012 2.419-.012 2.747 0 .268.18.58.688.482A10.019 10.019 0 0022 12.017C22 6.484 17.522 2 12 2z"
      clipRule="evenodd"
    />
  </svg>
);

const InstagramSocialIcon = ({ className = 'w-4 h-4' }: { className?: string }) => (
  <svg className={className} fill="currentColor" viewBox="0 0 24 24" aria-hidden="true">
    <path d="M7.75 2h8.5A5.75 5.75 0 0122 7.75v8.5A5.75 5.75 0 0116.25 22h-8.5A5.75 5.75 0 012 16.25v-8.5A5.75 5.75 0 017.75 2zm0 1.8A3.95 3.95 0 003.8 7.75v8.5a3.95 3.95 0 003.95 3.95h8.5a3.95 3.95 0 003.95-3.95v-8.5a3.95 3.95 0 00-3.95-3.95h-8.5zm9.1 1.45a1.2 1.2 0 110 2.4 1.2 1.2 0 010-2.4zM12 7a5 5 0 110 10 5 5 0 010-10zm0 1.8a3.2 3.2 0 100 6.4 3.2 3.2 0 000-6.4z" />
  </svg>
);

const LinkedInSocialIcon = ({ className = 'w-4 h-4' }: { className?: string }) => (
  <svg className={className} fill="currentColor" viewBox="0 0 24 24" aria-hidden="true">
    <path d="M19 3a2 2 0 012 2v14a2 2 0 01-2 2H5a2 2 0 01-2-2V5a2 2 0 012-2h14m-.5 15.5v-5.3a3.26 3.26 0 00-3.26-3.26c-.85 0-1.84.52-2.28 1.3v-1.11h-2.79v8.37h2.79v-4.93c0-.77.62-1.4 1.39-1.4a1.4 1.4 0 011.4 1.4v4.93h2.75M6.88 8.56a1.68 1.68 0 001.68-1.68c0-.93-.75-1.69-1.68-1.69a1.69 1.69 0 00-1.69 1.69c0 .93.76 1.68 1.69 1.68m1.39 9.94v-8.37H5.5v8.37h2.77z" />
  </svg>
);

// Roadmap Top-Right Mountain Illustration SVG matching Img 3
const MountainIllustration = () => (
  <svg viewBox="0 0 160 90" className="w-24 h-16 sm:w-28 sm:h-18" fill="none">
    {/* Clouds */}
    <ellipse cx="30" cy="40" rx="18" ry="10" fill="#F1F5F9" />
    <ellipse cx="130" cy="45" rx="20" ry="10" fill="#F1F5F9" />

    {/* Small Side Peaks */}
    <polygon points="20,80 50,45 80,80" fill="#64748B" />
    <polygon points="80,80 115,50 145,80" fill="#475569" />

    {/* Main Center Peak */}
    <polygon points="40,80 85,25 130,80" fill="#334155" />
    <polygon points="85,25 85,80 130,80" fill="#1E293B" opacity="0.2" />

    {/* Flagpole & Blue Flag on Peak matching Img 3 */}
    <line x1="85" y1="25" x2="85" y2="8" stroke="#0F172A" strokeWidth="2.5" strokeLinecap="round" />
    <path d="M 85 8 L 110 13 L 85 19 Z" fill="#2563EB" />
  </svg>
);

export default function AboutPage() {
  const whyFeatures = [
    {
      icon: <Scissors className="w-5 h-5 text-emerald-600" />,
      bg: 'bg-emerald-100/70',
      title: 'No Login',
      desc: 'Use DropLink instantly without creating an account or sharing any personal information.',
    },
    {
      icon: <Globe className="w-5 h-5 text-blue-600" />,
      bg: 'bg-blue-100/70',
      title: 'Browser Only',
      desc: '100% web-based. Works on any device with a modern browser.',
    },
    {
      icon: <Shield className="w-5 h-5 text-purple-600" />,
      bg: 'bg-purple-100/70',
      title: 'Privacy First',
      desc: "Your files are private and secure. We don't store any personal data.",
    },
    {
      icon: <Clock className="w-5 h-5 text-amber-600" />,
      bg: 'bg-amber-100/70',
      title: 'Auto Deletion',
      desc: 'Files are automatically deleted after the download or expiry time.',
    },
    {
      icon: <Zap className="w-5 h-5 text-teal-600" />,
      bg: 'bg-teal-100/70',
      title: 'No Limits',
      desc: 'Share any type of file quickly. No sign-up, no restrictions.',
    },
    {
      icon: <Lock className="w-5 h-5 text-rose-600" />,
      bg: 'bg-rose-100/70',
      title: 'Secure Transfer',
      desc: 'All transfers are secured with advanced encryption and best practices.',
    },
  ];

  return (
    <Container maxWidth="7xl" className="px-0 py-3 sm:py-6 space-y-4 sm:space-y-6">
      {/* 1. Hero Section Card with #FCFBFE Container Background */}
      <div className="bg-[#FCFBFE] rounded-2xl sm:rounded-3xl p-5 sm:p-8 border border-slate-200/80 shadow-xs grid grid-cols-1 lg:grid-cols-12 gap-6 items-center">
        <div className="lg:col-span-7 space-y-2.5 sm:space-y-3 text-center sm:text-left">
          <h1 className="text-2xl sm:text-4xl font-extrabold text-slate-900 tracking-tight">
            About Drop<span className="text-blue-600">Link</span>
          </h1>
          <p className="text-blue-600 font-bold text-base sm:text-xl">
            Instant. Secure. Private.
          </p>
          <p className="text-slate-600 text-xs sm:text-base leading-relaxed max-w-xl mx-auto sm:mx-0">
            DropLink is a modern, browser-based file transfer application that lets you share files instantly between any devices. No sign-ups, no installations, no limits on simplicity.
          </p>
        </div>
        <div className="lg:col-span-5 flex justify-center">
          <Image
            src="/about-page-peer.png"
            alt="About DropLink Peer Transfer"
            width={380}
            height={180}
            className="w-full max-w-[260px] sm:max-w-md h-auto object-contain select-none pointer-events-none"
            priority
            draggable={false}
          />
        </div>
      </div>

      {/* 2. Why DropLink? Section Card with #FCFBFE Container Background */}
      <div className="bg-[#FCFBFE] rounded-2xl sm:rounded-3xl p-5 sm:p-8 border border-slate-200/80 shadow-xs space-y-5 sm:space-y-6">
        <div>
          <h2 className="text-lg sm:text-2xl font-bold text-slate-900 mb-1">
            Why DropLink?
          </h2>
          <p className="text-xs sm:text-sm text-slate-500 font-medium">
            We built DropLink to make file sharing effortless, fast, and respectful of your privacy.
          </p>
        </div>

        {/* 6 Feature Items Grid */}
        <div className="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-6 gap-3.5 sm:gap-4">
          {whyFeatures.map((item, idx) => (
            <div
              key={idx}
              className="bg-white rounded-2xl p-4 border border-slate-200/80 shadow-2xs hover:shadow-xs hover:border-blue-300 transition-all flex flex-col items-center text-center group"
            >
              <div className={`w-10 h-10 ${item.bg} rounded-full flex items-center justify-center mb-3 group-hover:scale-110 transition-transform`}>
                {item.icon}
              </div>
              <h3 className="text-sm font-bold text-slate-900 mb-1.5">{item.title}</h3>
              <p className="text-xs text-slate-500 leading-relaxed">{item.desc}</p>
            </div>
          ))}
        </div>
      </div>

      {/* 3. Roadmap Section Card with #FCFBFE Container Background */}
      <div className="bg-[#FCFBFE] rounded-2xl sm:rounded-3xl p-5 sm:p-8 border border-slate-200/80 shadow-xs relative overflow-hidden">
        {/* Top Section Header with Mountain Illustration */}
        <div className="flex items-start justify-between mb-6 sm:mb-8">
          <div>
            <h2 className="text-lg sm:text-2xl font-bold text-slate-900 mb-1">
              Roadmap
            </h2>
            <p className="text-xs sm:text-sm text-slate-500 font-medium">
              Building the future of private file sharing.
            </p>
          </div>
          <div className="hidden sm:block">
            <MountainIllustration />
          </div>
        </div>

        {/* Timeline Progress Line */}
        <div className="relative pt-2 sm:pt-4 pb-2">
          {/* Horizontal Connecting Bar */}
          <div className="hidden md:block absolute top-8 left-1/6 right-1/6 h-0.5 bg-slate-200 z-0" />

          <div className="grid grid-cols-1 md:grid-cols-3 gap-4 sm:gap-6 relative z-10">
            {/* Phase 1 */}
            <div className="bg-slate-50/70 sm:bg-transparent rounded-2xl p-4 sm:p-0 border border-slate-200/60 sm:border-0 flex flex-col items-center text-center space-y-2">
              <div className="w-4 h-4 rounded-full bg-blue-600 border-4 border-white shadow-xs z-10" />
              <span className="bg-blue-100 text-blue-700 text-2xs font-extrabold px-2.5 py-0.5 rounded-full uppercase tracking-wider">
                Phase 1
              </span>
              <h4 className="text-sm font-bold text-slate-900">WebRTC Transfer</h4>
              <p className="text-xs text-slate-500 max-w-xs leading-relaxed">
                Direct peer-to-peer transfers for lightning-fast speed.
              </p>
              <span className="text-xs font-bold text-blue-600 pt-1">Q2 2025</span>
            </div>

            {/* Phase 2 */}
            <div className="bg-slate-50/70 sm:bg-transparent rounded-2xl p-4 sm:p-0 border border-slate-200/60 sm:border-0 flex flex-col items-center text-center space-y-2">
              <div className="w-4 h-4 rounded-full bg-purple-600 border-4 border-white shadow-xs z-10" />
              <span className="bg-purple-100 text-purple-700 text-2xs font-extrabold px-2.5 py-0.5 rounded-full uppercase tracking-wider">
                Phase 2
              </span>
              <h4 className="text-sm font-bold text-slate-900">End-to-End Encryption</h4>
              <p className="text-xs text-slate-500 max-w-xs leading-relaxed">
                Client-side encryption so only you and your recipient can access the files.
              </p>
              <span className="text-xs font-bold text-purple-600 pt-1">Q3 2025</span>
            </div>

            {/* Phase 3 */}
            <div className="bg-slate-50/70 sm:bg-transparent rounded-2xl p-4 sm:p-0 border border-slate-200/60 sm:border-0 flex flex-col items-center text-center space-y-2">
              <div className="w-4 h-4 rounded-full bg-emerald-600 border-4 border-white shadow-xs z-10" />
              <span className="bg-emerald-100 text-emerald-700 text-2xs font-extrabold px-2.5 py-0.5 rounded-full uppercase tracking-wider">
                Phase 3
              </span>
              <h4 className="text-sm font-bold text-slate-900">Cloud Storage (Optional)</h4>
              <p className="text-xs text-slate-500 max-w-xs leading-relaxed">
                Save and manage your files securely in the cloud with complete control.
              </p>
              <span className="text-xs font-bold text-emerald-600 pt-1">Live</span>
            </div>
          </div>
        </div>
      </div>

      {/* 4. Developer Section Card */}
      <div className="bg-[#FCFBFE] rounded-2xl sm:rounded-3xl p-5 sm:p-8 border border-slate-200/80 shadow-xs flex flex-col md:flex-row md:items-center md:justify-between gap-6">
        <div className="flex items-start sm:items-center gap-4">
          <div className="w-14 h-14 rounded-2xl bg-gradient-to-br from-blue-600 to-indigo-600 text-white flex items-center justify-center shrink-0 shadow-sm">
            <Code2 className="w-7 h-7" />
          </div>
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="text-lg sm:text-xl font-extrabold text-slate-900">
                Om Deshmukh
              </h2>
              <span className="px-2.5 py-0.5 rounded-full bg-blue-100 text-blue-700 text-xs font-bold">
                @omdeshmukh00
              </span>
            </div>
            <p className="text-xs sm:text-sm font-semibold text-blue-600">
              Creator &amp; Full-Stack Developer of DropLink
            </p>
            <p className="text-xs sm:text-sm text-slate-600 max-w-xl leading-relaxed">
              Built DropLink across Web (Next.js), Android (Flutter + native Kotlin), and Node.js WebRTC signaling with dual-database resilience, Bulk Classroom transfer, and DropLink AI.
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2.5">
          <a
            href="https://github.com/omdeshmukh00"
            target="_blank"
            rel="noopener noreferrer"
            aria-label="Om Deshmukh on GitHub"
            className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl bg-slate-900 hover:bg-slate-800 text-white text-xs sm:text-sm font-bold transition-colors shadow-xs"
          >
            <GithubSocialIcon className="w-4 h-4" />
            <span>GitHub</span>
            <ExternalLink className="w-3.5 h-3.5 opacity-70" />
          </a>
          <a
            href="http://instagram.com/omdeshmukh00"
            target="_blank"
            rel="noopener noreferrer"
            aria-label="Om Deshmukh on Instagram"
            className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl bg-gradient-to-r from-pink-600 to-rose-500 hover:from-pink-700 hover:to-rose-600 text-white text-xs sm:text-sm font-bold transition-colors shadow-xs"
          >
            <InstagramSocialIcon className="w-4 h-4" />
            <span>Instagram</span>
            <ExternalLink className="w-3.5 h-3.5 opacity-70" />
          </a>
          <a
            href="https://www.linkedin.com/in/omdeshmukh00/"
            target="_blank"
            rel="noopener noreferrer"
            aria-label="Om Deshmukh on LinkedIn"
            className="inline-flex items-center gap-2 px-4 py-2.5 rounded-xl bg-[#0A66C2] hover:bg-[#0958A8] text-white text-xs sm:text-sm font-bold transition-colors shadow-xs"
          >
            <LinkedInSocialIcon className="w-4 h-4" />
            <span>LinkedIn</span>
            <ExternalLink className="w-3.5 h-3.5 opacity-70" />
          </a>
        </div>
      </div>

      {/* 5. Our Promise Banner Card */}
      <div className="bg-blue-50/70 border border-blue-100 rounded-2xl p-4 sm:p-5 flex items-center gap-3.5 sm:gap-4 shadow-2xs">
        <div className="w-10 h-10 bg-white text-blue-600 rounded-xl flex items-center justify-center shrink-0 border border-blue-100 shadow-xs">
          <ShieldCheck className="w-5 h-5" />
        </div>
        <div className="space-y-0.5">
          <h4 className="text-xs sm:text-sm font-bold text-blue-600">Our Promise</h4>
          <p className="text-xs sm:text-sm text-slate-600 leading-relaxed">
            We believe file sharing should be simple, fast, and private. DropLink will always put your data and privacy first.
          </p>
        </div>
      </div>
    </Container>
  );
}
