import { PrismaClient } from '@prisma/client';
import { logger } from '../utils/logger';

declare global {
  // Prevent multiple instances of Prisma Client in development hot reloading
  // eslint-disable-next-line no-var
  var prismaGlobal: PrismaClient | undefined;
}

export const prisma =
  globalThis.prismaGlobal ??
  new PrismaClient({
    log: process.env.NODE_ENV === 'development' ? ['error', 'warn'] : ['error'],
  });

if (process.env.NODE_ENV !== 'production') {
  globalThis.prismaGlobal = prisma;
}

const PRISMA_COOLDOWN_MS = 30000;
let prismaHealthy = false;
let lastPrismaFailureAt = 0;

export function isPrismaHealthy(): boolean {
  if (prismaHealthy) return true;
  if (lastPrismaFailureAt > 0 && Date.now() - lastPrismaFailureAt < PRISMA_COOLDOWN_MS) {
    return false;
  }
  return false;
}

export function canTryPrisma(): boolean {
  if (prismaHealthy) return true;
  return Date.now() - lastPrismaFailureAt >= PRISMA_COOLDOWN_MS;
}

export function markPrismaHealthy(): void {
  prismaHealthy = true;
  lastPrismaFailureAt = 0;
}

export function markPrismaUnhealthy(reason?: unknown): void {
  const wasHealthy = prismaHealthy;
  prismaHealthy = false;
  lastPrismaFailureAt = Date.now();
  if (wasHealthy) {
    const msg = reason instanceof Error ? reason.message : String(reason || 'unknown');
    logger.warn(`⚠️ Supabase/Prisma marked paused or unavailable (MongoDB fallback active): ${msg}`);
  }
}

export async function connectPrisma(): Promise<void> {
  try {
    await prisma.$connect();
    await prisma.$queryRaw`SELECT 1`;
    markPrismaHealthy();
    logger.info('🐘 PostgreSQL / Supabase connected successfully via Prisma');
  } catch (error) {
    markPrismaUnhealthy(error);
    logger.warn('⚠️ Failed to connect to PostgreSQL/Supabase (will rely on MongoDB fallback):', error);
  }
}

export async function disconnectPrisma(): Promise<void> {
  try {
    await prisma.$disconnect();
    prismaHealthy = false;
    logger.info('🐘 PostgreSQL / Supabase disconnected gracefully.');
  } catch (error) {
    logger.error('❌ Error during Prisma disconnection:', error);
  }
}
