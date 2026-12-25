import type { Metadata, Viewport } from 'next';
import { Inter } from 'next/font/google';
import './globals.css';
import { Navbar } from '@/components/Navbar';
import { Footer } from '@/components/Footer';
import { PageTransition } from '@/components/PageTransition';
import { InstallPrompt, PWAStatus } from '@/components/pwa';
import { AiChatbot } from '@/components/AiChatbot';

const inter = Inter({
  subsets: ['latin'],
  variable: '--font-inter',
  weight: ['400', '500', '600', '700', '800', '900'],
  display: 'swap',
});

export const viewport: Viewport = {
  themeColor: '#2563eb',
  width: 'device-width',
  initialScale: 1,
  maximumScale: 1,
  userScalable: false,
};

const SITE_URL = 'https://droplink-indol.vercel.app';

const WEBSITE_STRUCTURED_DATA = {
  '@context': 'https://schema.org',
  '@type': 'WebSite',
  name: 'DropLink',
  alternateName: ['Droplink', 'DropLink P2P'],
  url: SITE_URL,
};

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  applicationName: 'DropLink',
  title: {
    default: 'DropLink - Instant Secure P2P File Sharing',
    template: '%s | DropLink',
  },
  description:
    'Transfer files between any devices using only your browser or Android app. No login, no installation, no cables.',
  keywords: [
    'DropLink',
    'file sharing',
    'p2p file transfer',
    'secure transfer',
    'QR code share',
    'Bulk Transfer',
    'PWA',
  ],
  authors: [{ name: 'Om Deshmukh', url: 'https://github.com/omdeshmukh00' }],
  creator: 'Om Deshmukh',
  publisher: 'DropLink',
  alternates: {
    canonical: '/',
  },
  openGraph: {
    type: 'website',
    locale: 'en_US',
    url: SITE_URL,
    siteName: 'DropLink',
    title: 'DropLink - Instant Secure P2P File Sharing',
    description:
      'Transfer files directly between any devices using WebRTC, QR codes, Share IDs, and Bulk Transfer sessions.',
    images: [
      {
        url: '/DropLink-logo.png',
        width: 512,
        height: 512,
        alt: 'DropLink Logo',
      },
    ],
  },
  twitter: {
    card: 'summary',
    title: 'DropLink - Instant Secure P2P File Sharing',
    description:
      'Transfer files directly between devices using WebRTC, QR codes, and Bulk Mode.',
    images: ['/DropLink-logo.png'],
  },
  manifest: '/manifest.webmanifest',
  icons: {
    icon: [
      { url: '/favicon-16x16.png', sizes: '16x16', type: 'image/png' },
      { url: '/favicon-32x32.png', sizes: '32x32', type: 'image/png' },
      { url: '/android-chrome-192x192.png', sizes: '192x192', type: 'image/png' },
      { url: '/DropLink-logo.png', sizes: '512x512', type: 'image/png' },
    ],
    apple: [
      { url: '/apple-touch-icon.png', sizes: '180x180', type: 'image/png' },
    ],
    shortcut: ['/favicon.ico'],
  },
  appleWebApp: {
    capable: true,
    statusBarStyle: 'default',
    title: 'DropLink',
  },
  formatDetection: {
    telephone: false,
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en" suppressHydrationWarning className={`${inter.variable} h-full antialiased`}>
      <head>
        <meta name="apple-mobile-web-app-title" content="DropLink" />
        <script
          type="application/ld+json"
          dangerouslySetInnerHTML={{ __html: JSON.stringify(WEBSITE_STRUCTURED_DATA) }}
        />
      </head>
      <body suppressHydrationWarning className="min-h-full flex flex-col bg-[#f7f9fb] text-slate-900 font-sans max-w-full overflow-x-clip">
        <PWAStatus />
        <Navbar />
        <main className="flex-grow flex flex-col items-center justify-center py-2 sm:py-4 px-4 sm:px-6 w-full max-w-7xl mx-auto overflow-x-clip">
          <PageTransition>{children}</PageTransition>
        </main>
        <InstallPrompt />
        <AiChatbot />
        <Footer />
      </body>
    </html>
  );
}

